let Keiro =
      https://raw.githubusercontent.com/shinzui/mori-schema/b8e715402b0f2174763590946d4573d32d292ca0/extensions/keiro/package.dhall
        sha256:44a33ac9b6295688056a297402d503bcc5cf5c67ecc6c75f2c8cb102e4cdce37

in  Keiro.KeiroModel::{
    , workspaces =
      [ -- generated: keiro-dsl 0.28.0.0 topology of domain/mondo.keiro-workspace (6 member specs)
        -- regenerate: .bin/keiro-dsl topology domain/mondo.keiro-workspace --format json > domain/mondo.service-topology.json
        Keiro.KeiroWorkspace::{
        , service = "mondo"
        , topology = "domain/mondo.service-topology.json"
        , workspace = Some "domain/mondo.keiro-workspace"
        }
      ]
    }
