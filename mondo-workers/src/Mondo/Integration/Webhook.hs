module Mondo.Integration.Webhook (Webhook, openWebhook, publishWebhook) where

import Control.Exception (try)
import Crypto.Hash (SHA256)
import Crypto.MAC.HMAC (HMAC, hmac, hmacGetDigest)
import Data.ByteString (ByteString)
import Data.ByteString.Char8 qualified as Bytes
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Text.Encoding qualified as Text
import Keiro.Outbox (PublishOutcome (..))
import Keiro.Outbox.Types (PublishRejection, mkPublishRejection)
import Network.HTTP.Client qualified as HTTP
import Network.HTTP.Client.TLS (newTlsManager)
import Network.HTTP.Types (statusCode)
import System.Timeout (timeout)

data Webhook = Webhook
  { manager :: !HTTP.Manager,
    request :: !HTTP.Request,
    secret :: !ByteString,
    timeoutMicros :: !Int,
    purged :: !PublishRejection
  }

openWebhook :: Text -> Text -> Int -> IO Webhook
openWebhook url secret waitMillis = do
  configured <- try @HTTP.HttpException (HTTP.parseRequest (Text.unpack url))
  request <- either (const (fail "Invalid Mondo webhook URL.")) pure configured
  manager <- newTlsManager
  purged <- either (const (fail "Invalid Mondo outbox rejection code.")) pure (mkPublishRejection "delivery_purged" Nothing)
  pure (Webhook manager request (Text.encodeUtf8 secret) (waitMillis * 1000) purged)

publishWebhook :: Webhook -> Maybe (Text, ByteString) -> IO PublishOutcome
publishWebhook webhook Nothing = pure (PublishRejected webhook.purged)
publishWebhook webhook (Just (delivery, body)) = do
  let signature = hmacGetDigest (hmac webhook.secret body :: HMAC SHA256)
      request =
        webhook.request
          { HTTP.method = "POST",
            HTTP.requestHeaders =
              [ ("Content-Type", "application/json"),
                ("Mondo-Event-Id", Text.encodeUtf8 delivery),
                ("Mondo-Signature", "sha256=" <> Bytes.pack (show signature))
              ],
            HTTP.requestBody = HTTP.RequestBodyBS body,
            HTTP.redirectCount = 0,
            HTTP.responseTimeout = HTTP.responseTimeoutMicro webhook.timeoutMicros,
            HTTP.checkResponse = \_ _ -> pure ()
          }
  attempted <- timeout webhook.timeoutMicros (try @HTTP.HttpException (HTTP.httpNoBody request webhook.manager))
  pure $ case attempted of
    Just (Right response) | let status = statusCode (HTTP.responseStatus response), status >= 200 && status < 300 -> PublishSucceeded
    Just (Right _) -> PublishFailed "Mondo webhook returned a non-success status."
    Just (Left _) -> PublishFailed "Mondo webhook connection failed."
    Nothing -> PublishFailed "Mondo webhook timed out."
