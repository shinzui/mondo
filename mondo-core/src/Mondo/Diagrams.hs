module Mondo.Diagrams (lifecycleDocument, lifecyclePath) where

import Data.Text (Text)
import Data.Text qualified as Text
import Keiki.Render.Mermaid (toMermaid)
import Mondo.Instrument.Generated.Transducer (instrumentTransducer)
import Mondo.Invitation.Generated.Transducer (invitationTransducer)
import Mondo.Response.Generated.Transducer (responseTransducer)
import System.Directory (doesFileExist, getCurrentDirectory)
import System.FilePath (takeDirectory, (</>))

lifecycleDocument :: Text
lifecycleDocument =
  Text.unlines
    [ "# Domain lifecycles",
      "",
      "## Instrument",
      "",
      "```mermaid",
      Text.stripEnd (toMermaid instrumentTransducer),
      "```",
      "",
      "## Invitation",
      "",
      "```mermaid",
      Text.stripEnd (toMermaid invitationTransducer),
      "```",
      "",
      "## Response",
      "",
      "```mermaid",
      Text.stripEnd (toMermaid responseTransducer),
      "```"
    ]

lifecyclePath :: IO FilePath
lifecyclePath = getCurrentDirectory >>= findRoot
  where
    findRoot directory = do
      workspace <- doesFileExist (directory </> "domain" </> "mondo.keiro-workspace")
      let parent = takeDirectory directory
      if workspace
        then pure (directory </> "docs" </> "diagrams" </> "domain-lifecycles.md")
        else
          if parent == directory
            then ioError (userError "Could not find the Mondo workspace")
            else findRoot parent
