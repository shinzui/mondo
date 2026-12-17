let Schema = https://raw.githubusercontent.com/shinzui/hurl-workbench/a29d26ad5e90aa762de88be18f06fddf67b6d02f/schema/package.dhall
  sha256:15d039bc9c099f0c89cc2e400dc59692ace74f002d21ee60d63065fd0ffce14b

in Schema.Workspace::{
  , schemaVersion = Schema.schemaVersion
  , parameters =
    [ Schema.Parameter::{ name = "base_url", defaultValue = Some "http://127.0.0.1:8080" }
    , Schema.Parameter::{ name = "public_url", defaultValue = Some "http://127.0.0.1:8081" }
    , Schema.Parameter::{ name = "owner_token", kind = Schema.ParameterKind.Secret }
    , Schema.Parameter::{ name = "other_token", kind = Schema.ParameterKind.Secret }
    , Schema.Parameter::{ name = "agent_token", kind = Schema.ParameterKind.Secret }
    ]
  , fragments =
    [ Schema.Fragment::{ name = "health", path = "tests/api/health.hurl" }
    , Schema.Fragment::{ name = "instruments", path = "tests/api/instruments.hurl" }
    , Schema.Fragment::{ name = "authoring", path = "tests/api/authoring.hurl" }
    , Schema.Fragment::{ name = "invitations", path = "tests/api/invitations.hurl" }
    , Schema.Fragment::{ name = "responses", path = "tests/api/responses.hurl" }
    , Schema.Fragment::{ name = "results", path = "tests/api/results.hurl" }
    , Schema.Fragment::{ name = "removal", path = "tests/api/removal.hurl" }
    , Schema.Fragment::{ name = "public-access", path = "tests/api/public-access.hurl" }
    , Schema.Fragment::{ name = "public", path = "tests/api/public.hurl" }
    , Schema.Fragment::{ name = "intake", path = "tests/api/intake.hurl" }
    , Schema.Fragment::{ name = "form", path = "tests/api/form.hurl" }
    ]
  , workflows =
    [ Schema.Workflow::{ name = "health", fragments = [ "health" ], parameters = [ "base_url" ] }
    , Schema.Workflow::{ name = "instruments", fragments = [ "instruments" ], parameters = [ "base_url", "owner_token", "other_token" ] }
    , Schema.Workflow::{ name = "authoring", fragments = [ "authoring" ], parameters = [ "base_url", "owner_token", "agent_token" ] }
    , Schema.Workflow::{ name = "invitations", fragments = [ "invitations" ], parameters = [ "base_url", "owner_token", "other_token" ] }
    , Schema.Workflow::{ name = "responses", fragments = [ "responses" ], parameters = [ "base_url", "owner_token", "other_token" ] }
    , Schema.Workflow::{ name = "results", fragments = [ "results" ], parameters = [ "base_url", "owner_token", "other_token", "agent_token" ] }
    , Schema.Workflow::{ name = "removal", fragments = [ "removal" ], parameters = [ "base_url", "owner_token", "agent_token" ] }
    , Schema.Workflow::{ name = "public-access", fragments = [ "public-access" ], parameters = [ "base_url", "owner_token", "other_token", "agent_token" ] }
    , Schema.Workflow::{ name = "public", fragments = [ "public" ], parameters = [ "base_url", "public_url", "owner_token" ] }
    , Schema.Workflow::{ name = "intake", fragments = [ "intake" ], parameters = [ "base_url", "public_url", "owner_token", "other_token" ] }
    , Schema.Workflow::{ name = "form", fragments = [ "form" ], parameters = [ "base_url", "public_url", "owner_token" ] }
    ]
  , recipes =
    [ Schema.Recipe::{ name = "health", workflow = "health", safety = Schema.Safety.ReadOnly }
    , Schema.Recipe::{ name = "instruments", workflow = "instruments", safety = Schema.Safety.Mutating }
    , Schema.Recipe::{ name = "authoring", workflow = "authoring", safety = Schema.Safety.Mutating }
    , Schema.Recipe::{ name = "invitations", workflow = "invitations", safety = Schema.Safety.Mutating }
    , Schema.Recipe::{ name = "responses", workflow = "responses", safety = Schema.Safety.Mutating }
    , Schema.Recipe::{ name = "results", workflow = "results", safety = Schema.Safety.Mutating }
    , Schema.Recipe::{ name = "removal", workflow = "removal", safety = Schema.Safety.Mutating }
    , Schema.Recipe::{ name = "public-access", workflow = "public-access", safety = Schema.Safety.Mutating }
    , Schema.Recipe::{ name = "public", workflow = "public", safety = Schema.Safety.Mutating }
    , Schema.Recipe::{ name = "intake", workflow = "intake", safety = Schema.Safety.Mutating }
    , Schema.Recipe::{ name = "form", workflow = "form", safety = Schema.Safety.Mutating }
    ]
  , suites =
    [ Schema.Suite::{ name = "smoke", runs = [ Schema.RunReference.Recipe "health" ], failFast = True }
    , Schema.Suite::{ name = "instruments", runs = [ Schema.RunReference.Recipe "instruments" ], failFast = True }
    , Schema.Suite::{ name = "authoring", runs = [ Schema.RunReference.Recipe "authoring" ], failFast = True }
    , Schema.Suite::{ name = "invitations", runs = [ Schema.RunReference.Recipe "invitations" ], failFast = True }
    , Schema.Suite::{ name = "responses", runs = [ Schema.RunReference.Recipe "responses" ], failFast = True }
    , Schema.Suite::{ name = "results", runs = [ Schema.RunReference.Recipe "results" ], failFast = True }
    , Schema.Suite::{ name = "removal", runs = [ Schema.RunReference.Recipe "removal" ], failFast = True }
    , Schema.Suite::{ name = "public-access", runs = [ Schema.RunReference.Recipe "public-access" ], failFast = True }
    , Schema.Suite::{ name = "public", runs = [ Schema.RunReference.Recipe "public" ], failFast = True }
    , Schema.Suite::{ name = "intake", runs = [ Schema.RunReference.Recipe "intake" ], failFast = True }
    , Schema.Suite::{ name = "form", runs = [ Schema.RunReference.Recipe "form" ], failFast = True }
    ]
}
