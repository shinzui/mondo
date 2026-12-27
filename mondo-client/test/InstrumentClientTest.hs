module Main (main) where

import Data.Text qualified as Text
import Data.Time (addUTCTime, getCurrentTime)
import Mondo.Api (ServiceApi (..))
import Mondo.Api.Problem (Problem (..), Result (..))
import Mondo.Client (bearerToken, instrumentClient)
import Mondo.Client qualified as Service
import Mondo.Instrument.Api (CreateInstrumentRequest (..), InstrumentApi (..), InstrumentResponse (..))
import Mondo.Instrument.AuthoringApi (AuthoringApi (..), RevisionPage (..), RevisionResponse (..))
import Mondo.Invitation.Api (InvitationResponse (..), LinkCredential (..), LinkInvitationRequest (..), LinkIssueResponse (..), LinkRequest (..), MyInvitation (..), MyInvitationPage (..), OwnerInvitationApi (..))
import Mondo.Results.Api (InstrumentResultsApi (..), IntakeReport (..), OwnerResponse (..), ProgramResponsePage (..), ResultsPage (..))
import Network.HTTP.Client (defaultManagerSettings, newManager)
import Relay.Pagination (Direction (..), Edge (..), PageRequest (..))
import Relay.Pagination.Conformance (Walk (..), walkBackward, walkForward)
import Relay.Pagination.Servant (backwardPage, forwardPage)
import Servant.Client (mkClientEnv, parseBaseUrl, runClientM)
import System.Environment (lookupEnv)

main :: IO ()
main = do
  endpoint <- lookupEnv "MONDO_BASE_URL"
  token <- lookupEnv "MONDO_OWNER_TOKEN"
  case (endpoint, token) of
    (Nothing, Nothing) -> putStrLn "Run scripts/http-conformance to exercise the typed client."
    (Just url, Just credential) -> do
      base <- parseBaseUrl url
      manager <- newManager defaultManagerSettings
      let auth = bearerToken (Text.pack credential)
          client = instrumentClient
          environment = mkClientEnv manager base
          replay title = runClientM (client.createInstrument auth "hurl-create" (CreateInstrumentRequest title "attributed")) environment
      result <- replay "Recruiting"
      case result of
        Right (Success instrument) -> do
          readBack <- runClientM (client.getInstrument auth instrument.instrumentId) environment
          case readBack of
            Right (Success view) | view == instrument -> pure ()
            _ -> fail "The typed client could not read the same instrument."
        _ -> fail "The typed client could not recover the instrument."
      changed <- replay "Different title"
      case changed of
        Right (Conflict problem) | problem.code == "request_key_conflict" -> pure ()
        _ -> fail "The typed client did not decode the conflict problem."
      revisionFixture <- lookupEnv "MONDO_REVISION_FIXTURE"
      case revisionFixture of
        Nothing -> pure ()
        Just instrument -> do
          let authoring = client.authoring auth (Text.pack instrument)
              fetch request = do
                let args = case request.direction of
                      Forward -> forwardPage request.pageSize request.cursor
                      Backward -> backwardPage request.pageSize request.cursor
                runClientM (authoring.listRevisions args) environment >>= \case
                  Right (RevisionPageOk page) -> pure page
                  _ -> fail "The typed client could not read a revision page."
              verifyWalk walked = case walked of
                Right walk | map (\edge -> edge.node.revision) walk.walkEdges == [1, 2] -> pure ()
                _ -> fail "The typed revision walk skipped or duplicated a revision."
          walkForward fetch 1 >>= verifyWalk
          walkBackward fetch 1 >>= verifyWalk
      resultsFixture <- lookupEnv "MONDO_RESULTS_FIXTURE"
      case resultsFixture of
        Nothing -> pure ()
        Just path -> do
          fixture <- map Text.pack . lines <$> readFile path
          agent <- lookupEnv "MONDO_AGENT_OWNER_TOKEN" >>= maybe (fail "Results fixture is missing its agent token.") pure
          case fixture of
            instrument : expected -> do
              let routes = Service.resultsClient (bearerToken (Text.pack agent)) instrument
                  fetch request = do
                    let args = case request.direction of
                          Forward -> forwardPage request.pageSize request.cursor
                          Backward -> backwardPage request.pageSize request.cursor
                    runClientM (routes.instrumentResponses (Just 2) args) environment >>= \case
                      Right (ResultsPageOk page) | page.revision == 2 && not page.withheld -> pure page.responses
                      _ -> fail "The typed client could not read a results page."
                  verifyWalk walked = case walked of
                    Right walk | map (\edge -> edge.node.responseId) walk.walkEdges == expected -> pure ()
                    _ -> fail "The results walk skipped, duplicated or reordered a response."
              walkForward fetch 1 >>= verifyWalk
              walkBackward fetch 1 >>= verifyWalk
              let body = LinkInvitationRequest (Just "typed-client-cancellation") Nothing Nothing
                  issue key = runClientM (client.inviteLinkHolder auth instrument key body) environment >>= linkIssue
                  linkIssue = \case
                    Right (Success issued) -> pure issued
                    _ -> fail "The typed client could not issue a link."
                  verifyPath issued =
                    case issued.link >>= (.token) of
                      Just raw | Service.invitationFormPath issued == Just ("/link/form#" <> raw) -> pure ()
                      _ -> fail "The typed client did not build a path for a disclosed link."
                  verifyNoPath issued
                    | Service.invitationFormPath issued == Nothing = pure ()
                    | otherwise = fail "The typed client built a path without a disclosed link."
              issued <- issue "typed-client-link"
              verifyPath issued
              issue "typed-client-link" >>= verifyNoPath
              issue "typed-client-link-duplicate" >>= verifyNoPath
              let links = Service.client.invitations auth issued.invitation.invitationId
                  replace = runClientM (links.replaceLink "typed-client-replace" (LinkRequest Nothing)) environment >>= linkIssue
              replace >>= verifyPath
              replace >>= verifyNoPath
              -- An agent acting for the owner reads the intake report.
              now <- getCurrentTime
              runClientM (routes.instrumentIntake (addUTCTime (-86400) now) now) environment >>= \case
                Right (Success report) | report.instrumentId == instrument -> pure ()
                Right refusal -> fail ("The typed client's intake report was refused: " <> show (fmap (const ()) refusal))
                Left failure -> fail ("The typed client could not read the intake report: " <> show failure)
            [] -> fail "The results fixture has no instrument."
      invitationsFixture <- lookupEnv "MONDO_INVITATION_FIXTURE"
      case invitationsFixture of
        Nothing -> pure ()
        Just path -> do
          expected <- map Text.pack . lines <$> readFile path
          recipient <- lookupEnv "MONDO_OTHER_TOKEN" >>= maybe (fail "Invitation fixture is missing its recipient token.") pure
          let fetch request = do
                let args = case request.direction of
                      Forward -> forwardPage request.pageSize request.cursor
                      Backward -> backwardPage request.pageSize request.cursor
                runClientM (Service.client.myInvitations (bearerToken (Text.pack recipient)) args) environment >>= \case
                  Right (MyInvitationPageOk page) -> pure page
                  _ -> fail "The typed client could not read an invitation page."
              verifyWalk walked = case walked of
                Right walk | map (\edge -> edge.node.invitation.invitationId) walk.walkEdges == expected -> pure ()
                _ -> fail "The invitation walk skipped, duplicated or reordered an invitation."
          walkForward fetch 1 >>= verifyWalk
          walkBackward fetch 1 >>= verifyWalk
    _ -> fail "Configure both the fixture URL and token."
