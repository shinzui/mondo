-- | The mounted application with one bearer token, shared by the server
-- test suites.
module ResponseHttpFixture
  ( verifyResponseSaveHttp,
    withFixtureApp,
    withFixtureAppTokens,
    fixtureSubject,
    sendJson,
    sendJsonAs,
  )
where

import Control.Exception (bracket)
import Control.Monad (unless)
import Data.Aeson (Value, encode, object, (.=))
import Data.ByteString (ByteString)
import Data.Text (Text)
import Data.Text.Encoding qualified as Text
import Mondo.App.Config (AppConfig)
import Mondo.Invitation.Command (InvitationId, invitationIdText)
import Mondo.Server.App (mkRuntimeApp)
import Mondo.Server.Identity (loadTokenDirectory)
import Network.HTTP.Types (Method, hAuthorization, hContentType, methodGet, methodPut, status200, status404)
import Network.Wai (Application, requestHeaders, requestMethod)
import Network.Wai.Test (SRequest (..), SResponse (..), defaultRequest, runSession, setPath, srequest)
import Servant.Health.Check (boolCheck)
import System.Directory (getTemporaryDirectory, removeFile)
import System.IO (hClose, hPutStr, openTempFile)

-- | The person the fixture's bearer token authenticates.
fixtureSubject :: Text
fixtureSubject = "person:response-recipient"

-- | Run an action against the mounted application, authenticated as
-- 'fixtureSubject'.
withFixtureApp :: AppConfig -> (Application -> IO a) -> IO a
withFixtureApp config =
  withFixtureAppTokens config "[{\"sha256\":\"ac2c93e1056d494d07b603bba4029be00abbd9b9fbe9bfca40b4a6181950b927\",\"subject\":\"person:response-recipient\",\"kind\":\"person\"}]"

-- | Run an action against the mounted application with the given token
-- directory, a JSON array of token entries.
withFixtureAppTokens :: AppConfig -> String -> (Application -> IO a) -> IO a
withFixtureAppTokens config entries use =
  bracket makeTokens removeFile $ \file -> do
    tokens <- loadTokenDirectory file >>= either (const (fail "Invalid test token directory.")) pure
    let healthy = boolCheck "all" (pure True)
    mkRuntimeApp config tokens healthy healthy >>= use
  where
    makeTokens = do
      directory <- getTemporaryDirectory
      (file, handle) <- openTempFile directory "mondo-response-test-tokens.json"
      hPutStr handle entries
      hClose handle
      pure file

-- | Send one authenticated request with an optional idempotency key and body.
sendJson :: Application -> Method -> ByteString -> Maybe ByteString -> Maybe Value -> IO SResponse
sendJson = sendJsonAs "mondo-test-response-bearer"

-- | Send one request with the given bearer token.
sendJsonAs :: ByteString -> Application -> Method -> ByteString -> Maybe ByteString -> Maybe Value -> IO SResponse
sendJsonAs bearer app method path key body =
  runSession
    ( srequest
        ( SRequest
            ((setPath defaultRequest path) {requestMethod = method, requestHeaders = credential : keyHeader <> contentType})
            (maybe "" encode body)
        )
    )
    app
  where
    credential = (hAuthorization, "Bearer " <> bearer)
    keyHeader = maybe [] (\value -> [("Idempotency-Key", value)]) key
    contentType = maybe [] (const [(hContentType, "application/json")]) body

verifyResponseSaveHttp :: AppConfig -> InvitationId -> Text -> IO ()
verifyResponseSaveHttp config invitation question =
  withFixtureApp config $ \app -> do
    let response = "/my/invitations/" <> Text.encodeUtf8 (invitationIdText invitation) <> "/response"
        unknown = "/my/invitations/invitation_01h455vb4pex5vsknk084sn02q/response/answers"
        patch = object ["expectedSaveCount" .= (0 :: Int), "answers" .= [object ["question" .= question, "answer" .= object ["kind" .= ("boolean" :: Text), "value" .= True]]]]
        save path = sendJson app methodPut path (Just "response-save-fixture") (Just patch)
    first <- save (response <> "/answers")
    replay <- save (response <> "/answers")
    readBack <- sendJson app methodGet response Nothing Nothing
    missing <- save unknown
    unless (first.simpleStatus == status200 && first.simpleBody == replay.simpleBody && first.simpleBody == readBack.simpleBody && missing.simpleStatus == status404) $
      fail "The mounted response route did not preserve the save, replay or authorization behavior."
