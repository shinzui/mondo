# The Instrument definition, public access and Response answer patches use application-owned v1 codecs.
# Reject additional opaque fields and every unrelated compiler warning.
def approved_boundaries:
  [
    ["Instrument event DraftReplaced .definition", "Definition", "mondo.instrument-definition.json"],
    ["Instrument event RevisionPublished .definition", "Definition", "mondo.instrument-definition.json"],
    ["Instrument event PublicAccessSet .access", "PublicAccess", "mondo.public-access.json"],
    ["Response event AnswersSaved .answerPatch", "AnswerPatch", "mondo.answer-patch.json"],
    ["Response event VisitorResponseSubmitted .answerPatch", "AnswerPatch", "mondo.answer-patch.json"]
  ];

def approved_boundary:
  . as $reported
  | any(approved_boundaries[];
      $reported.root == .[0]
        and $reported.path == (.[0] + " : " + .[1])
        and $reported.mappedType == .[1]
        and $reported.codecIdentity == .[2]
        and $reported.codecVersion == "1");

def approved_diagnostic:
  .message as $message
  | .severity == "warning" and .code == "CoverageOpaqueSurface"
    and any(approved_boundaries[]; $message == ("persisted mapped root contains opaque mapped boundaries (roots: " + .[0] + ")"));

.[0].ok and all(.[0].diagnostics[]; approved_diagnostic)
and all(.[1].opaqueBoundaries[]; approved_boundary)
