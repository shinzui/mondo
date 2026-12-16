# The recursive Instrument definition has one application-owned v1 codec.
# Reject additional opaque fields and every unrelated compiler warning.
def approved_definition_roots:
  ["Instrument event DraftReplaced .definition", "Instrument event RevisionPublished .definition"];

def approved_definition:
  .root as $root
  | (approved_definition_roots | index($root)) != null
    and .path == ($root + " : Definition")
    and .mappedType == "Definition"
    and .codecIdentity == "mondo.instrument-definition.json"
    and .codecVersion == "1";

def approved_diagnostic:
  .message as $message
  | .severity == "warning" and .code == "CoverageOpaqueSurface"
    and any(approved_definition_roots[]; $message == ("persisted mapped root contains opaque mapped boundaries (roots: " + . + ")"));

.[0].ok and all(.[0].diagnostics[]; approved_diagnostic)
and all(.[1].opaqueBoundaries[]; approved_definition)
