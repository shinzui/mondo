module ResponseHttpFixture (verifyResponseSaveHttp) where

import Control.Exception (bracket)
import Control.Monad (unless)
import Data.Aeson (encode, object, (.=))
import Data.Text (Text)
import Data.Text.Encoding qualified as Text
import Mondo.App.Config (AppConfig)
import Mondo.Invitation.Command (InvitationId, invitationIdText)
import Mondo.Server.App (mkRuntimeApp)
import Mondo.Server.Identity (loadTokenDirectory)
import Network.HTTP.Types (hAuthorization, hContentType, methodGet, methodPut, status200, status404)
import Network.Wai (requestHeaders, requestMethod)
import Network.Wai.Test (SRequest (..), SResponse (..), defaultRequest, runSession, setPath, srequest)
import Servant.Health.Check (boolCheck)
import System.Directory (getTemporaryDirectory, removeFile)
import System.IO (hClose, hPutStr, openTempFile)

verifyResponseSaveHttp :: AppConfig -> InvitationId -> Text -> IO ()
verifyResponseSaveHttp config invitation question =
  bracket makeTokens removeFile $ \file -> do
    tokens <- loadTokenDirectory file >>= either (const (fail "Invalid test token directory.")) pure
    let healthy = boolCheck "all" (pure True)
    app <- mkRuntimeApp config tokens healthy healthy
    let response = "/my/invitations/" <> Text.encodeUtf8 (invitationIdText invitation) <> "/response"
        unknown = "/my/invitations/invitation_01h455vb4pex5vsknk084sn02q/response/answers"
        credential = (hAuthorization, "Bearer mondo-test-response-bearer")
        key = ("Idempotency-Key", "response-save-fixture")
        patch = object ["expectedSaveCount" .= (0 :: Int), "answers" .= [object ["question" .= question, "answer" .= object ["kind" .= ("boolean" :: Text), "value" .= True]]]]
        request method path headers body =
          srequest (SRequest ((setPath defaultRequest path) {requestMethod = method, requestHeaders = credential : headers}) body)
        save path = request methodPut path [key, (hContentType, "application/json")] (encode patch)
    (first, replay, readBack, missing) <-
      runSession
        ((,,,) <$> save (response <> "/answers") <*> save (response <> "/answers") <*> request methodGet response [] "" <*> save unknown)
        app
    unless (first.simpleStatus == status200 && first.simpleBody == replay.simpleBody && first.simpleBody == readBack.simpleBody && missing.simpleStatus == status404) $
      fail "The mounted response route did not preserve the save, replay or authorization behavior."
  where
    makeTokens = do
      directory <- getTemporaryDirectory
      (file, handle) <- openTempFile directory "mondo-response-test-tokens.json"
      hPutStr handle "[{\"sha256\":\"ac2c93e1056d494d07b603bba4029be00abbd9b9fbe9bfca40b4a6181950b927\",\"subject\":\"person:response-recipient\",\"kind\":\"person\"}]"
      hClose handle
      pure file
