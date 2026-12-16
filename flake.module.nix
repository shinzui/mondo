{
  perSystem = { ... }: {
    # The DSL owns these bytes and records their hashes in its scaffold ledger.
    treefmt.settings.global.excludes = [
      "mondo-core/src/**/Generated/**"
      "mondo-core/src/keiro-dsl-conformance.workspace.*/keiro-*-conformance.cabal"
      "mondo-core/src/keiro-dsl-conformance.workspace.*/src/Main.hs"
    ];
  };
}
