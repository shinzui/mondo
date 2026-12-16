-- The schema pin is the commit `mori init` selected (mori v8.0.0.0, 2026-12-16).
let Schema =
      https://raw.githubusercontent.com/shinzui/mori-schema/b8e715402b0f2174763590946d4573d32d292ca0/package.dhall
        sha256:04ed841410adb9a6c574b903aa10633127b3f0ba4344a242f434f6482a5f6886

in  Schema.Project::{
    , project = Schema.ProjectIdentity::{
      , name = "mondo"
      , namespace = "shinzui"
      , stableId = Some "project_01m9ykggjpe2rsnw8m9hqg4wvd"
      , type = Schema.PackageType.Application
      , language = Schema.Language.Haskell
      , lifecycle = Schema.Lifecycle.Experimental
      , description = Some
          "Mondo (問答) — typed questions asked of many respondents and the answers they give: instruments, revisions, invitations, and responses for members, agents, customers, and public visitors. An independent project that joins Kikan through a binding. Specification stage."
      , domains = [ "Structured Input", "Surveys", "Forms" ]
      , owners = [ "shinzui" ]
      }
    , repos =
      [ Schema.Repo::{
        , name = "mondo"
        , github = Some "shinzui/mondo"
        , localPath = Some "."
        }
      ]
    , docs =
      [ Schema.DocRef::{
        , key = "initial-spec"
        , kind = Schema.DocKind.Spec
        , audience = Schema.DocAudience.Internal
        , description = Some
            "Mondo initial specification (pre-implementation): instruments and revisions, answer domains, invitations, responses, adaptive paths with Shikumi decision programs, identity policies, the public boundary, published facts, ports and the Kikan binding, acceptance, and open decisions"
        , location = Schema.DocLocation.LocalFile "docs/initial-spec.md"
        }
      , Schema.DocRef::{
        , key = "readme"
        , kind = Schema.DocKind.Guide
        , audience = Schema.DocAudience.Internal
        , description = Some
            "What Mondo is, why it is named 問答 (question and answer), and how it stands apart from and joins the Kikan platform"
        , location = Schema.DocLocation.LocalFile "README.md"
        }
      ]
    }
