-- The schema pin is the commit `mori init` selected (mori v8.0.0.0, 2026-12-16).
let Schema =
      https://raw.githubusercontent.com/shinzui/mori-schema/b8e715402b0f2174763590946d4573d32d292ca0/package.dhall
        sha256:04ed841410adb9a6c574b903aa10633127b3f0ba4344a242f434f6482a5f6886

let dependency =
      \(name : Text) -> \(source : Schema.DependencySource) -> \(scope : Schema.DependencyScope) -> \(bounds : Text) ->
        Schema.Dependency.WithAugmentation
          { name = name
          , extraDocs = [] : List Schema.DocRef.Type
          , localPathOverride = None Text
          , kind = None Schema.DependencyKind
          , source = Some source
          , scope = Some scope
          , versionConstraint = Some bounds
          }

let released =
      \(name : Text) -> \(bounds : Text) ->
        dependency name Schema.DependencySource.Hackage Schema.DependencyScope.Regular bounds

let local =
      \(name : Text) ->
        dependency name Schema.DependencySource.Local Schema.DependencyScope.Regular "==0.1.0.0"

let testDependency =
      \(name : Text) -> \(bounds : Text) ->
        dependency name Schema.DependencySource.Hackage Schema.DependencyScope.Test bounds

let package =
      \(name : Text) -> \(kind : Schema.PackageType) -> \(dependencies : List Schema.Dependency) ->
        Schema.Package::{
        , name = name
        , path = Some name
        , type = kind
        , language = Schema.Language.Haskell
        , dependencies = dependencies
        }

in  Schema.Project::{
    , project = Schema.ProjectIdentity::{
      , name = "mondo"
      , namespace = "shinzui"
      , stableId = Some "project_01m9ykggjpe2rsnw8m9hqg4wvd"
      , type = Schema.PackageType.Application
      , language = Schema.Language.Haskell
      , lifecycle = Schema.Lifecycle.Experimental
      , description = Some
          "Mondo (問答) — typed questions asked of many respondents and the answers they give: instruments, revisions, invitations, and responses for members, agents, customers, and public visitors. An independent project that joins Kikan through a binding. Invited API in development."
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
    , packages =
      [ package "mondo-core" Schema.PackageType.Library
          [ released "haskell/aeson:aeson" ">=2.2 && <2.4"
          , released "haskell/bytestring:bytestring" ">=0.12 && <0.13"
          , released "containers" ">=0.7 && <0.8"
          , released "contravariant" ">=1.5 && <1.6"
          , released "kazu-yamamoto/crypton:crypton" ">=1.0 && <1.2"
          , released "directory" ">=1.3 && <1.4"
          , released "effectful/effectful:effectful-core" ">=2.7.1.1 && <2.8"
          , released "filepath" ">=1.5 && <1.6"
          , released "hasql/hasql:hasql" ">=1.10 && <1.11"
          , released "hasql/hasql:hasql-dynamic-statements" ">=0.5.1 && <0.6"
          , released "hasql/hasql:hasql-pool" ">=1.2 && <1.5"
          , released "hasql/hasql:hasql-transaction" ">=1.2 && <1.3"
          , released "iand675/hs-opentelemetry:hs-opentelemetry-api" ">=1.0 && <1.1"
          , released "iand675/hs-opentelemetry:hs-opentelemetry-sdk" ">=1.0 && <1.1"
          , released "shinzui/keiki:keiki" "^>=0.9.1.0"
          , released "shinzui/keiro:keiro" "^>=0.28.0.0"
          , released "shinzui/keiro:keiro-migrations" "^>=0.28.0.0"
          , released "shinzui/kiroku:kiroku-store" "^>=0.13.0.2"
          , released "ekmett/lens:lens" ">=5.3 && <5.4"
          , released "MMZK1526/mmzk-typeid:mmzk-typeid" ">=0.6 && <0.8"
          , released "network-uri" ">=2.6.4.2 && <2.7"
          , released "optparse-applicative" ">=0.18 && <0.20"
          , released "shinzui/pg-migrate:pg-migrate" "^>=1.3.0.0"
          , released "jappeace/ram:ram" ">=0.22 && <0.23"
          , released "scientific" ">=0.3.10 && <0.4"
          , released "shinzui/relay-pagination:relay-pagination" "^>=0.2.0.0"
          , released "shinzui/relay-pagination:relay-pagination-hasql" "^>=0.2.0.0"
          , released "shinzui/settei:settei" "^>=0.3.0.0"
          , released "shinzui/settei:settei-env" "^>=0.3.0.0"
          , released "shinzui/settei:settei-kubernetes" "^>=0.3.0.0"
          , released "shinzui/settei:settei-optparse-applicative" "^>=0.3.0.0"
          , released "shinzui/settei:settei-yaml" "^>=0.3.0.0"
          , released "text" ">=2.1 && <2.2"
          , released "time" ">=1.14 && <1.15"
          , testDependency "QuickCheck" ">=2.16 && <2.20"
          , testDependency "tasty" ">=1.4 && <1.6"
          , testDependency "tasty-hunit" ">=0.10 && <0.11"
          ]
      , package "mondo-api" Schema.PackageType.Library
          [ local "mondo-core"
          , released "ekmett/lens:lens" ">=5.3 && <5.4"
          , released "http-media" ">=0.8 && <0.9"
          , released "haskell-servant/servant:servant" ">=0.20.2 && <0.21"
          , released "haskell/aeson:aeson" ">=2.2 && <2.4"
          , released "haskell/bytestring:bytestring" ">=0.12 && <0.13"
          , released "shinzui/openapi-hs:openapi-hs" ">=5.0 && <5.1"
          , released "shinzui/relay-pagination:relay-pagination" "^>=0.2.0.0"
          , released "shinzui/relay-pagination:relay-pagination-servant" "^>=0.2.0.0"
          , released "shinzui/servant-health:servant-health" ">=0.1.0.0 && <0.2"
          , released "shinzui/servant-openapi-hs:servant-openapi-hs" ">=5.1 && <5.2"
          , released "well-typed/generics-sop:sop-core" ">=0.5 && <0.6"
          , released "text" ">=2.1 && <2.2"
          , released "time" ">=1.14 && <1.15"
          , testDependency "tasty" ">=1.4 && <1.6"
          , testDependency "tasty-hunit" ">=0.10 && <0.11"
          ]
      , package "mondo-server" Schema.PackageType.Application
          [ local "mondo-core"
          , local "mondo-api"
          , released "haskell/aeson:aeson" ">=2.2 && <2.4"
          , released "haskell/bytestring:bytestring" ">=0.12 && <0.13"
          , released "case-insensitive" ">=1.2 && <1.3"
          , released "containers" ">=0.7 && <0.8"
          , released "kazu-yamamoto/crypton:crypton" ">=1.0 && <1.2"
          , released "effectful/effectful:effectful-core" ">=2.7.1.1 && <2.8"
          , released "hasql/hasql:hasql-transaction" ">=1.2 && <1.3"
          , released "http-types" ">=0.12 && <0.13"
          , released "iand675/hs-opentelemetry:hs-opentelemetry-api" ">=1.0 && <1.1"
          , released "shinzui/keiro:keiro" "^>=0.28.0.0"
          , released "shinzui/kiroku:kiroku-store" "^>=0.13.0.2"
          , released "jappeace/ram:ram" ">=0.22 && <0.23"
          , released "haskell-servant/servant:servant" ">=0.20.2 && <0.21"
          , released "haskell-servant/servant:servant-server" ">=0.20.2 && <0.21"
          , released "MMZK1526/mmzk-typeid:mmzk-typeid" ">=0.6 && <0.8"
          , released "shinzui/relay-pagination:relay-pagination" "^>=0.2.0.0"
          , released "shinzui/relay-pagination:relay-pagination-servant" "^>=0.2.0.0"
          , released "shinzui/servant-health:servant-health" ">=0.1.0.0 && <0.2"
          , local "mondo-migrations"
          , released "shinzui/pg-migrate:pg-migrate" "^>=1.3.0.0"
          , released "shinzui/settei:settei" "^>=0.3.0.0"
          , released "text" ">=2.1 && <2.2"
          , released "time" ">=1.14 && <1.15"
          , released "unix" ">=2.8 && <2.9"
          , released "yesodweb/wai:wai" ">=3.2 && <3.3"
          , released "yesodweb/wai:wai-extra" ">=3.1 && <3.2"
          , released "yesodweb/wai:warp" ">=3.4 && <3.5"
          , testDependency "directory" ">=1.3 && <1.4"
          , testDependency "tasty" ">=1.4 && <1.6"
          , testDependency "tasty-hunit" ">=0.10 && <0.11"
          ]
      , package "mondo-workers" Schema.PackageType.Worker
          [ local "mondo-core"
          , local "mondo-migrations"
          , released "simonmar/async:async" ">=2.2 && <2.3"
          , released "haskell/bytestring:bytestring" ">=0.12 && <0.13"
          , released "kazu-yamamoto/crypton:crypton" ">=1.0 && <1.2"
          , released "snoyberg/http-client:http-client" ">=0.7 && <0.8"
          , released "snoyberg/http-client:http-client-tls" ">=0.3.6 && <0.5"
          , released "http-types" ">=0.12 && <0.13"
          , released "effectful/effectful:effectful-core" ">=2.7.1.1 && <2.8"
          , released "shinzui/keiro:keiro" "^>=0.28.0.0"
          , released "shinzui/kiroku:kiroku-store" "^>=0.13.0.2"
          , released "shinzui/kiroku:shibuya-kiroku-adapter" "^>=0.8.0.0"
          , released "shinzui/shibuya:shibuya-core" "^>=0.13.0.1"
          , released "text" ">=2.1 && <2.2"
          , released "time" ">=1.14 && <1.15"
          , released "shinzui/pg-migrate:pg-migrate" "^>=1.3.0.0"
          , released "unix" ">=2.8 && <2.9"
          , testDependency "tasty" ">=1.4 && <1.6"
          , testDependency "tasty-hunit" ">=0.10 && <0.11"
          ]
      , package "mondo-migrations" Schema.PackageType.Tool
          [ released "haskell/aeson:aeson" ">=2.2 && <2.4"
          , released "haskell/bytestring:bytestring" ">=0.12 && <0.13"
          , released "containers" ">=0.7 && <0.8"
          , released "hasql/hasql:hasql" ">=1.10 && <1.11"
          , released "shinzui/keiro:keiro-migrations" "^>=0.28.0.0"
          , released "shinzui/kiroku:kiroku-store-migrations" "^>=0.7.3.0"
          , released "optparse-applicative" ">=0.18 && <0.20"
          , released "shinzui/pg-migrate:pg-migrate" "^>=1.3.0.0"
          , released "shinzui/pg-migrate:pg-migrate-cli" "^>=1.3.0.0"
          , released "shinzui/pg-migrate:pg-migrate-embed" "^>=1.3.0.0"
          , released "text" ">=2.1 && <2.2"
          , testDependency "shinzui/keiro:keiro-test-support" "^>=0.28.0.0"
          ]
      , package "mondo-client" Schema.PackageType.Client
          [ local "mondo-api"
          , released "haskell-servant/servant:servant-client" ">=0.20.3 && <0.21"
          , released "haskell-servant/servant:servant-client-core" ">=0.20.3 && <0.21"
          , released "http-types" ">=0.12 && <0.13"
          , released "text" ">=2.1 && <2.2"
          , testDependency "snoyberg/http-client:http-client" ">=0.7 && <0.8"
          , testDependency "shinzui/relay-pagination:relay-pagination" "^>=0.2.0.0"
          , testDependency "shinzui/relay-pagination:relay-pagination-conformance" "^>=0.2.0.0"
          , testDependency "shinzui/relay-pagination:relay-pagination-servant" "^>=0.2.0.0"
          ]
      ]
    , apis =
      [ Schema.Api::{
        , name = "mondo-api"
        , type = Schema.ApiType.OpenAPI
        , specPath = "docs/openapi.json"
        , owner = "mondo-api"
        , ownerRef = Some Schema.MoriRef::{
          , namespace = "shinzui"
          , name = "mondo"
          , kind = Some Schema.MoriArtifactKind.Package
          , key = Some "mondo-api"
          }
        }
      , Schema.Api::{
        , name = "mondo-public-api"
        , type = Schema.ApiType.OpenAPI
        , specPath = "docs/openapi-public.json"
        , owner = "mondo-api"
        , ownerRef = Some Schema.MoriRef::{
          , namespace = "shinzui"
          , name = "mondo"
          , kind = Some Schema.MoriArtifactKind.Package
          , key = Some "mondo-api"
          }
        }
      ]
    , okfBundles =
      [ Schema.OkfBundle::{
        , name = "adrs"
        , path = "docs/adr"
        , okfVersion = "0.2"
        , profile = Some "docs/adr/profile.dhall"
        , description = Some "Mondo architecture decisions"
        }
      , Schema.OkfBundle::{
        , name = "friction-log"
        , path = "docs/friction-log"
        , okfVersion = "0.2"
        , profile = Some "docs/friction-log/profile.dhall"
        , description = Some "Friction met while implementing plans"
        }
      , Schema.OkfBundle::{
        , name = "reviews"
        , path = "docs/reviews"
        , okfVersion = "0.2"
        , profile = Some "docs/reviews/profile.dhall"
        , description = Some "Records of reviews of Mondo's code and plans"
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
