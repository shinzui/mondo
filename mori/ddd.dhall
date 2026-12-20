-- DDD model for mondo, bootstrapped on 2026-12-19 from domain/mondo.keiro-workspace
-- (6 member specs, keiro-dsl language 6), README.md, docs/initial-spec.md, docs/adr/,
-- and the hand-written coordination in mondo-workers/ and mondo-core/.
-- The specs carry no comments, so meaning comes from the docs and the code.
-- Every inferred value carries a `-- REVIEW:` comment.
let Ddd =
      https://raw.githubusercontent.com/shinzui/mori-schema/b8e715402b0f2174763590946d4573d32d292ca0/extensions/ddd/package.dhall
        sha256:161f306c24b3585cb7615bd9a6010758215f6284867fc3073442fbfe02c9edc6

let Schema =
      https://raw.githubusercontent.com/shinzui/mori-schema/b8e715402b0f2174763590946d4573d32d292ca0/package.dhall
        sha256:04ed841410adb9a6c574b903aa10633127b3f0ba4344a242f434f6482a5f6886

let event =
      \(message : Text) ->
        Ddd.CoordinationMessage::{ message, kind = Ddd.MessageKind.Event }

let command =
      \(message : Text) ->
        Ddd.CoordinationMessage::{ message, kind = Ddd.MessageKind.Command }

let step =
      \(order : Natural) ->
      \(message : Text) ->
      \(kind : Ddd.MessageKind) ->
      \(from : Text) ->
      \(to : Text) ->
        Ddd.FlowStep::{ order, message, kind, from, to }

let Cmd = Ddd.MessageKind.Command

let Evt = Ddd.MessageKind.Event

-- Public facts leave through a signed webhook on contract channel mondo.v1. No
-- registered project consumes the channel (`mori keiro participants --topic mondo.v1`
-- matched none), so the receiver is named by its channel.
let factReceiver = "webhook:mondo.v1"

let mondoContext =
      Schema.MoriRef::{
      , namespace = "shinzui"
      , name = "mondo"
      , kind = Some Schema.MoriArtifactKind.DddContext
      , key = Some "mondo"
      }

in  Ddd.DddModel::{
    , -- evidence: mori.dhall (domains = [ "Structured Input", "Surveys", "Forms" ])
      domain = Some "Structured Input"
    , subdomains =
      [ -- evidence: docs/adr/mondo-bounded-context.md:15 ("Keep structured questioning in one
        -- Mondo bounded context"); README.md:3-5. The docs describe one model, so one subdomain.
        Ddd.Subdomain::{
        , key = "structured-questioning"
        , name = "Structured Questioning"
        , -- REVIEW: inferred; no doc classifies the subdomain. Mondo exists to own this
          -- capability (docs/adr/mondo-bounded-context.md:30), which suggests Core.
          kind = Ddd.SubdomainKind.Core
        , description = Some
            "Asking typed questions of many respondents and keeping the answers they give."
        }
      ]
    , contexts =
      [ -- evidence: domain/mondo.keiro-workspace:1 (service mondo); README.md:3-5 (purpose);
        -- docs/adr/mondo-bounded-context.md:30-34 (what the context owns)
        Ddd.BoundedContext::{
        , key = "mondo"
        , name = "Mondo"
        , purpose = Some
            "Ask typed questions of many respondents and keep what they answer: instruments and their immutable revisions, invitations to answer, and the responses given."
        , subdomain = Some "structured-questioning"
        , -- REVIEW: inferred; mori.dhall sets lifecycle Experimental and README.md:85-88
          -- says the public endpoint is not ready to expose and several policies are planned.
          status = Some Ddd.ContextStatus.Emerging
        }
      ]
    , aggregates =
      [ -- evidence: domain/mondo/instrument.keiro:32 (aggregate Instrument);
        -- docs/initial-spec.md:121-128 and docs/adr/mondo-bounded-context.md:40-49 (meaning)
        -- keiro: mori://shinzui/mondo/keiro/aggregates/mondo/Instrument
        Ddd.Aggregate::{
        , key = "instrument"
        , name = "Instrument"
        , context = Some "mondo"
        , contextRef = Some mondoContext
        , description = Some
            "A data collection instrument: the typed questions an author publishes to collect answers, with their answer domains and branching rules. It owns authoring, identity policy, publication of revisions, public access, opening and closing."
        , commands =
          [ "CreateInstrument"
          , "ReplaceDraft"
          , "PublishRevision"
          , "ChangeSettings"
          , "ChangeIdentityPolicy"
          , "OpenInstrument"
          , "SetDeadline"
          , "SetPublicAccess"
          , "CloseInstrument"
          ]
        , events =
          [ "InstrumentCreated"
          , "DraftReplaced"
          , "RevisionPublished"
          , "InstrumentSettingsChanged"
          , "InstrumentIdentityPolicyChanged"
          , "InstrumentOpened"
          , "InstrumentDeadlineSet"
          , "PublicAccessSet"
          , "InstrumentClosed"
          ]
        , invariants =
          [ -- instrument.keiro:94-103, 272-281 (rejected IdentityPolicyNotSupported);
            -- README.md:86-87 (confidential and anonymous policies remain planned)
            "An instrument can be created with, or changed to, only the attributed identity policy until the confidential and anonymous policies are built."
          , -- instrument.keiro:173-183, 217-227 (rejected DraftChanged)
            "A draft replacement must name the next draft sequence, so an edit made against a stale draft is refused."
          , -- instrument.keiro:185-188, 229-232 (rejected PublishRequiresPerson)
            "Only a person can publish a revision; an agent cannot."
          , -- instrument.keiro:190-210, 234-249; docs/adr/10-freeze-reviewed-revisions-and-question-domains.md
            "Publishing requires a saved draft, the next revision number, and the exact draft sequence the publisher reviewed."
          , -- docs/adr/10-freeze-reviewed-revisions-and-question-domains.md ("checks each question
            -- against its first published domain"); README.md:19-20
            "A published revision never changes, and a question keeps the answer domain it was first published with; a change of meaning needs a new question identifier."
          , -- instrument.keiro:287-301 (NoPublishedRevision, RetentionPeriodRequired);
            -- docs/adr/10-freeze-reviewed-revisions-and-question-domains.md
            "An instrument can be opened only after a revision is published and a positive retention period is set."
          , -- instrument.keiro:256-266 (rejected InvalidSettings)
            "Settings require a minimum group size of at least one."
          , -- instrument.keiro:268-270, 283-285 (SettingsFixed, IdentityPolicyFixed);
            -- docs/adr/10-freeze-reviewed-revisions-and-question-domains.md ("Opening fixes policy and settings")
            "Once an instrument is open its settings and identity policy are fixed."
          , -- instrument.keiro:217-254; docs/adr/mondo-bounded-context.md:46-47
            "A draft stays editable, and new revisions can be published, while the instrument is open."
          , -- instrument.keiro:315-335 (PublicAccessRequiresPerson);
            -- docs/adr/19-store-public-access-on-the-instrument.md
            "Only a person who owns the instrument may set its public access, and only while it is a draft or open."
          , -- instrument.keiro:337-344, 169-171; docs/adr/10-freeze-reviewed-revisions-and-question-domains.md
            "Only an open instrument can be closed; closing is final, and closing again changes nothing."
          , -- instrument.keiro:121-163, 311-313 (rejected InstrumentAlreadyClosed)
            "A closed instrument accepts no further changes."
          , -- instrument.keiro:303-305 (no-op InstrumentUnchanged)
            "Opening an instrument that is already open changes nothing."
          ]
        }
      , -- evidence: domain/mondo/invitation.keiro:49 (aggregate Invitation);
        -- docs/adr/mondo-bounded-context.md:51-57; docs/adr/12-pin-invitations-to-a-fixed-audience-and-revision.md
        -- keiro: mori://shinzui/mondo/keiro/aggregates/mondo/Invitation
        Ddd.Aggregate::{
        , key = "invitation"
        , name = "Invitation"
        , context = Some "mondo"
        , contextRef = Some mondoContext
        , description = Some
            "Asks one respondent to answer one instrument, usually by a deadline. It owns that respondent's eligibility, the revision pinned at issue, the deadline, and the versions of a link holder's link."
        , commands =
          [ "InviteSubject"
          , "InviteLinkHolder"
          , "IssueLink"
          , "RevokeLink"
          , "RevokeInvitation"
          , "ExtendDeadline"
          , "DeclineInvitation"
          , "ExpireInvitation"
          , "ExpireInvitationOnClose"
          ]
        , events =
          [ "SubjectInvited"
          , "LinkHolderInvited"
          , "LinkIssued"
          , "LinkRevoked"
          , "InvitationRevoked"
          , "InvitationDeadlineExtended"
          , "InvitationDeclined"
          , "InvitationExpired"
          , "InvitationExpiredOnClose"
          ]
        , invariants =
          [ -- docs/adr/12-pin-invitations-to-a-fixed-audience-and-revision.md ("reserves one
            -- invitation per instrument and subject kind and reference"); docs/adr/mondo-bounded-context.md:55-56;
            -- invitation.keiro:156-162 (rejected InvitationAlreadyExists)
            "A respondent receives at most one invitation per instrument, and an invitation is issued only once."
          , -- docs/adr/12-pin-invitations-to-a-fixed-audience-and-revision.md ("pins the current
            -- published revision, policy and effective deadline"); docs/initial-spec.md:139-140
            "An invitation is pinned to the revision, identity policy and deadline that were current when it was issued."
          , -- invitation.keiro:113-126, 164-180 (LinkNotAllowed, InvalidLinkSequence)
            "Only a link-holder invitation carries links; its first link is number one and each new link must be the next number."
          , -- docs/adr/13-deliver-invitation-links-once.md ("One active generation is enforced");
            -- invitation.keiro:182-192 (RevokeLink accepted only for the active current link, otherwise no-op)
            "At most one link of an invitation is active; revoking a link that is not the active current one changes nothing."
          , -- invitation.keiro:200-210 (rejected InvalidInvitationDeadline)
            "A deadline can only be extended to a later time, and only before the current deadline has passed."
          , -- invitation.keiro:218-228 (no-op InvitationDeadlineNotDue);
            -- docs/adr/12-pin-invitations-to-a-fixed-audience-and-revision.md ("An old timer becomes obsolete after an extension")
            "An invitation expires by deadline only when its expected deadline has passed; an early or superseded expiry changes nothing."
          , -- docs/adr/mondo-bounded-context.md:56-57; invitation.keiro:194-234
            "Decline, revocation and expiry end eligibility, and each also deactivates the current link."
          , -- invitation.keiro:236-342 (InvitationEnded rejections and InvitationUnchanged no-ops)
            "An ended invitation refuses new links and deadline extensions, and repeating an ending changes nothing."
          , -- invitation.keiro:230-234; mondo-workers/src/Mondo/Invitation/Worker.hs:114-165
            "Closing the instrument expires every invitation that is still issued."
          ]
        }
      , -- evidence: domain/mondo/response.keiro:75 (aggregate Response);
        -- docs/adr/mondo-bounded-context.md:59-66; docs/initial-spec.md:149-151
        -- keiro: mori://shinzui/mondo/keiro/aggregates/mondo/Response
        -- 6 identity-only guards in response.keiro are stream pinning and are not invariants.
        Ddd.Aggregate::{
        , key = "response"
        , name = "Response"
        , context = Some "mondo"
        , contextRef = Some mondoContext
        , description = Some
            "One respondent's answers to one revision, saved in part and submitted once. It owns participation: opening starts it even with no answers, and one stream per response lets it be removed without touching anyone else's answers."
        , commands =
          [ "OpenResponse"
          , "SaveAnswers"
          , "SubmitResponse"
          , "SubmitVisitorResponse"
          , "ExpireResponse"
          , "WithdrawResponse"
          ]
        , events =
          [ "ResponseOpened"
          , "AnswersSaved"
          , "ResponseSubmitted"
          , "VisitorResponseSubmitted"
          , "ResponseExpired"
          , "ResponseWithdrawn"
          ]
        , invariants =
          [ -- response.keiro:115-124, 130-139 (rejected InvalidResponseRevision)
            "A response always answers a published revision."
          , -- docs/adr/15-reserve-one-response-per-invitation.md
            "An invitation admits at most one response, reserved when the response is opened, and the reservation outlives the response's removal."
          , -- docs/adr/mondo-bounded-context.md:60; response.keiro:161-171, 201-203, 223-225, 257-259
            "Only an unfinished response accepts saves."
          , -- response.keiro:161-186, 210-213 (rejected ResponseChanged)
            "A save or a submission must name the current save count, so a write made against a stale view is refused."
          , -- docs/adr/14-validate-answers-against-the-pinned-revision.md; docs/adr/mondo-bounded-context.md:60-61
            "Answers and the path are validated against the pinned revision's question domains."
          , -- docs/adr/mondo-bounded-context.md:61; response.keiro:205-208 (no-op ResponseUnchanged)
            "A response is submitted once; repeating the same submission changes nothing."
          , -- docs/adr/20-accept-a-visitor-response-as-one-command-without-an-invitation.md;
            -- response.keiro:130-155
            "A visitor's response is created already submitted in a single command, with no invitation, and every later visitor submission on it changes nothing."
          , -- docs/adr/mondo-bounded-context.md:62; response.keiro:188-195, 215-217, 231-233, 265-267
            "Expiry ends only an unfinished response; for any other response it changes nothing."
          , -- docs/adr/mondo-bounded-context.md:62; response.keiro:239-271
            "An in-progress or submitted response can be withdrawn, an expired one cannot, and withdrawal is final."
          , -- docs/adr/mondo-bounded-context.md:84-87
            "Once a submission is committed, a later expiry, decline or revocation of the invitation cannot undo it."
          ]
        }
      ]
    , reactors =
      [ -- evidence: mondo-workers/src/Mondo/Invitation/Worker.hs:114-127 (subscription
        -- mondo-expire-invitations-on-close on the Instrument category), 148-183 (drain and expire);
        -- docs/adr/12-pin-invitations-to-a-fixed-audience-and-revision.md ("The close subscription
        -- and each timer recheck eligibility under the append transaction"). Hand-written: no keiro node.
        Ddd.Reactor::{
        , key = "expire-invitations-on-close"
        , name = "Expire invitations on close"
        , context = "mondo"
        , description = Some
            "When an instrument closes, ends every invitation that can still be answered. A storage failure is retried after a pause, and an undecodable stored event halts the subscription."
        , trigger = event "InstrumentClosed"
        , consumes = [ event "InstrumentClosed" ]
        , emits = [ command "ExpireInvitationOnClose" ]
        , actions =
          [ "Page through the closed instrument's outstanding invitations and send ExpireInvitationOnClose to each"
          ]
        , idempotencyStrategy =
            "Each expiry rechecks eligibility under the invitation lock in the append transaction; an invitation that has already ended answers with no change, so a redelivered close expires nothing twice."
        , implementation = Some
            "Mondo.Invitation.Worker.invitationCloseProcessor (mondo-workers), subscription mondo-expire-invitations-on-close"
        , flows = [ "instrument-close-ends-invitations" ]
        }
      , -- evidence: mondo-workers/src/Mondo/Response/Worker.hs:23-48 (subscription
        -- mondo-expire-responses on the Invitation category; four ending events handled alike);
        -- mondo-core/src/Mondo/Response/Expiration.hs:15-33; docs/adr/mondo-bounded-context.md:87-88.
        -- Hand-written: no keiro node.
        -- REVIEW: one reactor for four events because the handler treats them alike; the
        -- schema describes a reactor as a reaction to one event.
        Ddd.Reactor::{
        , key = "expire-response-when-invitation-ends"
        , name = "Expire the response when its invitation ends"
        , context = "mondo"
        , description = Some
            "When an invitation's eligibility ends, expires the unfinished response it admitted. A storage failure is retried after a pause, and an undecodable stored event halts the subscription."
        , trigger = event "InvitationRevoked"
        , consumes =
          [ event "InvitationRevoked"
          , event "InvitationDeclined"
          , event "InvitationExpired"
          , event "InvitationExpiredOnClose"
          ]
        , emits = [ command "ExpireResponse" ]
        , actions =
          [ "Each of InvitationRevoked, InvitationDeclined, InvitationExpired and InvitationExpiredOnClose triggers it"
          , "Look up the response reserved by the invitation and send ExpireResponse when it is still in progress and its retention has not passed"
          ]
        , idempotencyStrategy =
            "The reservation and the response state are read under the invitation lock and checked again in the append guard; a submitted, expired or withdrawn response is left alone, so redelivery is harmless."
        , implementation = Some
            "Mondo.Response.Worker.responseExpiryProcessor (mondo-workers), subscription mondo-expire-responses; Mondo.Response.Expiration (mondo-core)"
        , flows =
          [ "instrument-close-ends-invitations", "invitation-deadline-expiry" ]
        }
      ]
    , processManagers =
      [ -- evidence: mondo-core/src/Mondo/Invitation/Command.hs:77-88 (a deadline timer is scheduled
        -- in the append guard of InviteSubject, InviteLinkHolder and ExtendDeadline);
        -- mondo-core/src/Mondo/Invitation/Timer.hs:28-77 (purpose invitation-deadline, mondo.timer_targets);
        -- mondo-workers/src/Mondo/Invitation/Worker.hs:39-112 (timer worker, fireDeadline);
        -- docs/adr/12-pin-invitations-to-a-fixed-audience-and-revision.md. Hand-written: no keiro node.
        -- REVIEW: classified as a process manager because it owns a durable deadline, although
        -- it keeps no coordinator stream.
        Ddd.ProcessManager::{
        , key = "invitation-deadline"
        , name = "Invitation deadline"
        , context = "mondo"
        , description = Some
            "Expires an invitation when its deadline passes. Issuing or extending an invitation with a deadline schedules a durable timer; an extension makes the earlier timer obsolete."
        , durableState =
          [ "pending deadline timer, identified by an opaque timer id"
          , "timer target row: invitation id and the expected deadline"
          ]
        , correlationKeys = [ "invitationId" ]
        , correlationRule =
            "One pending timer per scheduled deadline of an invitation, mapped to the invitation through its timer target row"
        , transactionBoundary =
            "The timer and its target row commit with the invitation append that set the deadline. When the timer fires, the expiry is appended in its own guarded transaction, and the target row is removed and the timer retired afterwards."
        , idempotencyStrategy =
            "ExpireInvitation carries the expected deadline, and the invitation answers with no change when the deadline has moved or has not yet passed, so a superseded or repeated timer expires nothing."
        , retryPolicy =
            "The timer worker retries a failed firing up to 12 attempts and requeues a claim stuck for 15 seconds; a timer that fires before the database clock reaches the deadline is left to fire again."
        , -- REVIEW: inferred from the timer worker's maxAttempts and keiro's general timer
          -- behaviour; Mondo states no dead-letter handling of its own.
          deadLetterPolicy =
            "After 12 failed attempts the timer stops retrying and the invitation stays issued."
        , -- REVIEW: inferred; no runbook. Closing the instrument expires every issued invitation
          -- through expire-invitations-on-close, which covers an exhausted timer.
          repairProcedure =
            "An invitation whose deadline timer is exhausted remains issued until the instrument closes, which expires it; no other repair is documented."
        , replayEvidence =
            "There is no coordinator stream. The pending timer and the mondo.timer_targets row are authoritative, and the Invitation stream's deadline decides whether expiry still applies."
        , consumes =
          [ event "SubjectInvited"
          , event "LinkHolderInvited"
          , event "InvitationDeadlineExtended"
          ]
        , emits = [ command "ExpireInvitation" ]
        , timers =
          [ Ddd.CoordinationTimer::{
            , key = "invitation-deadline"
            , name = "Invitation deadline"
            , deadline = "The invitation's deadline as issued or last extended"
            , emits = command "ExpireInvitation"
            }
          ]
        , implementation = Some
            "Mondo.Invitation.Timer and Mondo.Invitation.Command (mondo-core); Mondo.Invitation.Worker.withInvitationTimers (mondo-workers)"
        , flows = [ "invitation-deadline-expiry" ]
        }
      , -- evidence: mondo-core/src/Mondo/ProjectionCatalog/ProjectionCatalogHoles.hs:142-145
        -- (retention scheduled when ResponseOpened, ResponseSubmitted, VisitorResponseSubmitted and
        -- ResponseExpired are applied); mondo-core/src/Mondo/Removal/Timer.hs:22-55 (purpose
        -- response-retention, supersedes the earlier timer); mondo-core/src/Mondo/Response/Retention.hs:16-29;
        -- mondo-workers/src/Mondo/Removal/Worker.hs:31-39 (scan of due responses);
        -- docs/adr/17-suppress-and-hard-delete-responses-from-a-worklist.md. Hand-written: no keiro node.
        -- REVIEW: classified as a process manager because it owns a durable deadline, although
        -- it keeps no coordinator stream.
        Ddd.ProcessManager::{
        , key = "response-retention"
        , name = "Response retention"
        , context = "mondo"
        , description = Some
            "Starts the removal of a response when its retention period falls due: counted from opening while the response is in progress, then from submission or expiry. A save keeps the due time."
        , durableState =
          [ "pending retention timer, identified by an opaque timer id"
          , "timer target row: response id, the response stage and the expected due time"
          , "retention due time on the response's live state row"
          ]
        , correlationKeys = [ "responseId" ]
        , correlationRule =
            "One pending retention timer per response; scheduling a new one cancels the earlier timer"
        , transactionBoundary =
            "The retention timer is scheduled in the same transaction that applies the response event to its live state. When it fires, the retention removal begins in its own transaction under the response's locks."
        , idempotencyStrategy =
            "The firing checks the response's current stage and due time against the ones the timer recorded, and a response already under removal is not taken again, so a superseded or repeated timer starts nothing."
        , retryPolicy =
            "The timer worker retries a failed firing up to 12 attempts; independently, the removal worker scans for due responses every half second and starts any removal a timer missed."
        , -- REVIEW: inferred; the half-second scan of due responses backs up every timer, so an
          -- exhausted timer is not the end of the attempt.
          deadLetterPolicy =
            "No dead letter: a due response stays eligible and the periodic scan starts its removal."
        , -- REVIEW: inferred from docs/adr/17-suppress-and-hard-delete-responses-from-a-worklist.md
          -- ("Treat a due response as unavailable even when workers are paused").
          repairProcedure =
            "Restart the worker: a due response is already unavailable to readers, and the scan of due responses starts its removal."
        , replayEvidence =
            "There is no coordinator stream. The mondo.response_state due time, the pending timer and its mondo.timer_targets row are authoritative."
        , consumes =
          [ event "ResponseOpened"
          , event "ResponseSubmitted"
          , event "VisitorResponseSubmitted"
          , event "ResponseExpired"
          ]
        , -- REVIEW: PolicyRetention and VisitorRetention name the removal requests in
          -- Mondo.Removal (RemovalRequest); they are not keiro commands on an aggregate.
          emits = [ command "PolicyRetention", command "VisitorRetention" ]
        , timers =
          [ Ddd.CoordinationTimer::{
            , key = "response-retention"
            , name = "Response retention"
            , deadline =
                "The retention period after opening while in progress, then after submission or expiry"
            , emits = command "PolicyRetention"
            , description = Some
                "A visitor's submitted response, which has no invitation, starts VisitorRetention instead."
            }
          ]
        , implementation = Some
            "Mondo.Removal.Timer, Mondo.Response.Retention and Mondo.ProjectionCatalog.ProjectionCatalogHoles (mondo-core); Mondo.Invitation.Worker.fireDeadline and Mondo.Removal.Worker (mondo-workers)"
        , flows = [ "response-retention-removal" ]
        }
      , -- evidence: mondo-core/src/Mondo/Removal.hs:53-69 (RemovalRequest), 114 (beginRemoval),
        -- 317 (scheduleRemovalResume), 522-696 (finishRemoval, pendingRemovals);
        -- mondo-core/src/Mondo/Response/Withdrawal.hs:28-45 (withdrawal begins the removal in the
        -- WithdrawResponse append guard); mondo-workers/src/Mondo/Removal/Worker.hs:16-49;
        -- mondo-workers/src/Mondo/Invitation/Worker.hs:71-84 (removal-resume timer);
        -- docs/adr/17-suppress-and-hard-delete-responses-from-a-worklist.md;
        -- docs/adr/mondo-bounded-context.md:95-114 (removal is a procedure, not a fourth aggregate);
        -- README.md:340-402. Hand-written: no keiro node.
        Ddd.ProcessManager::{
        , key = "response-removal"
        , name = "Response removal"
        , context = "mondo"
        , description = Some
            "Removes responses, and for an erasure the respondent's invitations, credentials and receipts, from a durable worklist. One authorized decision suppresses access at once; a privileged worker then hard-deletes each target stream and records completion only after verifying the streams are gone. Causes are respondent withdrawal, operator erasure, retention, and the owner's discard of visitor responses."
        , durableState =
          [ "removal audit row: cause, authorizing role, instrument, started and completed times, verified count"
          , "worklist of target streams and the subject being erased, cleared when the removal completes"
          , "pending resume timer and its timer target row"
          ]
        , correlationKeys = [ "removalId" ]
        , correlationRule =
            "One removal job per authorized decision; an erasure of a subject that already has a job returns that job"
        , transactionBoundary =
            "The audit row, the worklist claim, the suppression of access, the resume timer and, for a withdrawal, the WithdrawResponse append commit in one transaction. Each deletion step then runs in its own transaction, and completion is recorded in a final one."
        , idempotencyStrategy =
            "Each request is claimed under its idempotency key and receipt, so a retry returns the existing job; a target stream that is already absent counts as deleted, and completion is recorded once, after every target is verified absent."
        , retryPolicy =
            "The removal worker resumes every pending job each half second, and the resume timer retries up to 12 attempts. An active history lease delays hard deletion, and the job reports waiting_on_lease until the lease ends."
        , -- REVIEW: inferred; no dead-letter path appears in Mondo.Removal or its worker.
          deadLetterPolicy =
            "No dead letter: an unfinished job stays in the worklist and is resumed until it completes."
        , repairProcedure =
            "Restart the worker, which resumes every pending job from the worklist, including one whose stream disappeared before its checkpoint was recorded. Operators follow a job with GET /operator/removals/{removalId}."
        , replayEvidence =
            "There is no coordinator stream, and hard deletion leaves no history to replay. The mondo.removal_audit row and the worklist tables are authoritative; the audit keeps the cause, the role, the timestamps and the verified count after the targets are gone."
        , consumes =
          [ command "OperatorErasure"
          , command "RespondentWithdrawal"
          , command "PolicyRetention"
          , command "VisitorRetention"
          , command "VisitorDiscard"
          ]
        , emits = [ command "WithdrawResponse" ]
        , timers =
          [ Ddd.CoordinationTimer::{
            , key = "removal-resume"
            , name = "Removal resume"
            , deadline = "Immediately, at the time the removal begins"
            , -- REVIEW: names Mondo.Removal.finishRemoval; no command type exists for it.
              emits = command "FinishRemoval"
            , description = Some
                "Hands the new job to the timer worker so that it resumes even if no sweep runs."
            }
          ]
        , implementation = Some
            "Mondo.Removal, Mondo.Removal.Timer, Mondo.Response.Withdrawal and Mondo.Response.Retention (mondo-core); Mondo.Removal.Worker and Mondo.Invitation.Worker.fireDeadline (mondo-workers)"
        , flows = [ "response-withdrawal", "response-retention-removal" ]
        }
      ]
    , mappings =
      [ -- evidence: domain/mondo/contract.keiro:4-85 (contract mondo, schemaVersion 1, topic
        -- mondo.v1); mondo-core/src/Mondo/Integration/Producer.hs (outbox enqueue in the append
        -- transaction); mondo-workers/src/Mondo/Integration/Worker.hs and Webhook.hs (signed webhook);
        -- docs/adr/11-deliver-committed-facts-through-a-signed-webhook.md;
        -- docs/adr/mondo-bounded-context.md:32-34 ("Consumers see authorized queries and versioned
        -- public facts only"). No registered consumer of mondo.v1.
        Ddd.ContextMapping::{
        , upstream = "mondo"
        , upstreamRef = Some mondoContext
        , downstream = factReceiver
        , pattern = Ddd.RelationshipPattern.PublishedLanguage
        , notes = Some
            "Contract mondo (schema version 1) on channel mondo.v1, delivered as an HMAC-SHA256-signed webhook with Mondo-Event-Id and Mondo-Signature headers. Facts: RevisionPublished, InstrumentOpened, InstrumentClosed, InvitationIssued, InvitationRevoked, InvitationExpired, ResponseSubmitted, ResponseWithdrawn, IntakeLimitReached. Receivers deduplicate by event id."
        }
      ]
    , flows =
      [ -- evidence: instrument.keiro:341-344; mondo-workers/src/Mondo/Invitation/Worker.hs:114-183;
        -- mondo-workers/src/Mondo/Response/Worker.hs:23-48; mondo-core/src/Mondo/Integration/Producer.hs
        -- (CloseInstrument and ExpireInvitationOnClose enqueue InstrumentClosed and InvitationExpired)
        Ddd.MessageFlow::{
        , key = "instrument-close-ends-invitations"
        , name = "Closing an instrument ends its open invitations"
        , description = Some
            "The owner closes the instrument; expire-invitations-on-close expires each issued invitation, and expire-response-when-invitation-ends then expires any unfinished response. Each step's fact is published with its append."
        , steps =
          [ step 1 "CloseInstrument" Cmd "instrument owner" "mondo"
          , step 2 "InstrumentClosed" Evt "mondo" "mondo"
          , step 3 "InstrumentClosed" Evt "mondo" factReceiver
          , step 4 "ExpireInvitationOnClose" Cmd "mondo" "mondo"
          , step 5 "InvitationExpiredOnClose" Evt "mondo" "mondo"
          , step 6 "InvitationExpired" Evt "mondo" factReceiver
          , step 7 "ExpireResponse" Cmd "mondo" "mondo"
          , step 8 "ResponseExpired" Evt "mondo" "mondo"
          ]
        }
      , -- evidence: mondo-core/src/Mondo/Invitation/Command.hs:77-88; mondo-workers/src/Mondo/Invitation/Worker.hs:60-112;
        -- invitation.keiro:107-111, 218-223; mondo-core/src/Mondo/Integration/Producer.hs (InviteSubject
        -- and InviteLinkHolder enqueue InvitationIssued; ExpireInvitation enqueues InvitationExpired)
        Ddd.MessageFlow::{
        , key = "invitation-deadline-expiry"
        , name = "An invitation expires at its deadline"
        , description = Some
            "Issuing an invitation with a deadline schedules the invitation-deadline timer; when it fires the invitation expires, and expire-response-when-invitation-ends expires any unfinished response. InviteLinkHolder and ExtendDeadline schedule the timer the same way, and a decline or revocation reaches ExpireResponse through the same reactor."
        , steps =
          [ step 1 "InviteSubject" Cmd "instrument owner" "mondo"
          , step 2 "SubjectInvited" Evt "mondo" "mondo"
          , step 3 "InvitationIssued" Evt "mondo" factReceiver
          , step 4 "ExpireInvitation" Cmd "mondo" "mondo"
          , step 5 "InvitationExpired" Evt "mondo" "mondo"
          , step 6 "InvitationExpired" Evt "mondo" factReceiver
          , step 7 "ExpireResponse" Cmd "mondo" "mondo"
          , step 8 "ResponseExpired" Evt "mondo" "mondo"
          ]
        }
      , -- evidence: mondo-core/src/Mondo/Response/Withdrawal.hs:28-45; mondo-core/src/Mondo/Removal.hs:522;
        -- docs/adr/17-suppress-and-hard-delete-responses-from-a-worklist.md ("Commit one answer-free
        -- withdrawal fact with the response decision"); README.md:395-399
        Ddd.MessageFlow::{
        , key = "response-withdrawal"
        , name = "A respondent withdraws a response"
        , description = Some
            "Withdrawal hides the response at commit and begins a response-removal job in the same transaction; the job hard-deletes the response stream once the answer-free withdrawal fact has had up to 60 seconds to be delivered. Operator erasure and the owner's discard of visitor responses enter response-removal directly, change no response state and publish no fact."
        , steps =
          [ step 1 "WithdrawResponse" Cmd "respondent" "mondo"
          , step 2 "ResponseWithdrawn" Evt "mondo" "mondo"
          , step 3 "ResponseWithdrawn" Evt "mondo" factReceiver
          , step 4 "FinishRemoval" Cmd "mondo" "mondo"
          ]
        }
      , -- evidence: mondo-core/src/Mondo/ProjectionCatalog/ProjectionCatalogHoles.hs:142-145;
        -- mondo-core/src/Mondo/Response/Retention.hs:29-60; docs/adr/17-suppress-and-hard-delete-responses-from-a-worklist.md
        Ddd.MessageFlow::{
        , key = "response-retention-removal"
        , name = "A response is removed when its retention falls due"
        , description = Some
            "A submitted response schedules its retention timer; at the due time response-retention begins a retention removal and response-removal hard-deletes the response. ResponseOpened and ResponseExpired schedule the timer the same way, and a visitor's response begins VisitorRetention instead. Retention publishes no fact."
        , steps =
          [ step 1 "ResponseSubmitted" Evt "mondo" "mondo"
          , step 2 "PolicyRetention" Cmd "mondo" "mondo"
          , step 3 "FinishRemoval" Cmd "mondo" "mondo"
          ]
        }
      ]
    , glossary =
      [ -- evidence: README.md:14-18; docs/initial-spec.md:121-125
        Ddd.GlossaryTerm::{
        , term = "Instrument"
        , definition =
            "The set of typed questions an author publishes to collect answers, in the sense of a data collection instrument. A landing-page signup form and a team survey are both instruments, whether presented on a page, through the API or in a conversation."
        , context = Some "mondo"
        , aliases = [ "questionnaire", "form" ]
        }
      , -- evidence: README.md:19-20; docs/initial-spec.md:130-132
        Ddd.GlossaryTerm::{
        , term = "Revision"
        , definition =
            "One published, numbered state of an instrument: its questions, answer domains, conditions and consent text. Revisions never change, and every response stays tied to the revision it answered."
        , context = Some "mondo"
        }
      , -- evidence: docs/initial-spec.md:134-137
        Ddd.GlossaryTerm::{
        , term = "Question"
        , definition =
            "A prompt with an answer domain and a required flag. Its identifier is stable across revisions and names one meaning and one answer domain; changing either needs a new identifier."
        , context = Some "mondo"
        }
      , -- evidence: docs/initial-spec.md:165-166
        Ddd.GlossaryTerm::{
        , term = "Section"
        , definition =
            "A group of consecutive questions in a revision, with an optional heading. Sections keep question order and do not affect paths, answer validation or results."
        , context = Some "mondo"
        }
      , -- evidence: README.md:21-23; docs/initial-spec.md:139-140
        Ddd.GlossaryTerm::{
        , term = "Invitation"
        , definition =
            "A request to one respondent to answer one instrument, usually by a deadline, tied to the revision that was current when it was issued."
        , context = Some "mondo"
        }
      , -- evidence: docs/adr/mondo-bounded-context.md:52-53; docs/adr/13-deliver-invitation-links-once.md
        Ddd.GlossaryTerm::{
        , term = "Link"
        , definition =
            "A replaceable credential for one link-holder invitation, disclosed once when issued. Rotating it invalidates its predecessor without changing who can answer."
        , context = Some "mondo"
        }
      , -- evidence: docs/initial-spec.md:141-148
        Ddd.GlossaryTerm::{
        , term = "Respondent"
        , definition =
            "Whoever answers an instrument: a subject, a link holder or a visitor."
        , context = Some "mondo"
        }
      , -- evidence: docs/initial-spec.md:146; docs/adr/mondo-bounded-context.md:53-54
        Ddd.GlossaryTerm::{
        , term = "Subject"
        , definition =
            "A signed-in person or agent, known to Mondo by an opaque reference from the authentication port with a flag that separates agents from people."
        , context = Some "mondo"
        }
      , -- evidence: docs/initial-spec.md:147; docs/adr/mondo-bounded-context.md:54
        Ddd.GlossaryTerm::{
        , term = "Link holder"
        , definition =
            "A known person who does not sign in and is identified only through the invitation link they hold."
        , context = Some "mondo"
        }
      , -- evidence: docs/initial-spec.md:148; docs/adr/20-accept-a-visitor-response-as-one-command-without-an-invitation.md
        Ddd.GlossaryTerm::{
        , term = "Visitor"
        , definition =
            "Anyone answering a public instrument, with no invitation and no identity Mondo knows."
        , context = Some "mondo"
        }
      , -- evidence: README.md:24; docs/initial-spec.md:149-151
        Ddd.GlossaryTerm::{
        , term = "Response"
        , definition =
            "One respondent's answers to one revision, saved in part and submitted once. It is in progress, submitted, expired or withdrawn, and records whether it was collected by form, API or conversation."
        , context = Some "mondo"
        }
      , -- evidence: README.md:25-27; docs/adr/mondo-bounded-context.md:68-91
        Ddd.GlossaryTerm::{
        , term = "Participation"
        , definition =
            "What starts when a respondent opens a response. Reading an invitation or its consent text alone leaves it unstarted; progress combines who was invited with who started and who submitted."
        , context = Some "mondo"
        }
      , -- evidence: README.md:28-31; docs/initial-spec.md:153-154
        Ddd.GlossaryTerm::{
        , term = "Path"
        , definition =
            "The ordered list of questions a respondent was actually asked, with the reason each branch was taken."
        , context = Some "mondo"
        }
      , -- evidence: README.md:32-33; docs/initial-spec.md:293-299
        Ddd.GlossaryTerm::{
        , term = "Identity policy"
        , definition =
            "Whether an instrument's answers are attributed, confidential or anonymous. The respondent reads it before the first question, and it cannot change after the first answer."
        , context = Some "mondo"
        }
      , -- evidence: docs/initial-spec.md:150-151; domain/mondo/shared.keiro (enum CollectionMode)
        Ddd.GlossaryTerm::{
        , term = "Collection mode"
        , definition =
            "How a response was collected: through a form, the API, or a conversation."
        , context = Some "mondo"
        }
      , -- evidence: docs/adr/19-store-public-access-on-the-instrument.md
        Ddd.GlossaryTerm::{
        , term = "Public access"
        , definition =
            "An instrument's setting for accepting visitors: whether it is enabled, the allowed origins, whether plain posts and proof of work apply, the daily cap, the success URL and the form's locale."
        , context = Some "mondo"
        }
      , -- evidence: docs/adr/24-cap-a-public-instruments-daily-intake-and-announce-the-full-cap.md; README.md:232-237
        Ddd.GlossaryTerm::{
        , term = "Daily cap"
        , definition =
            "The most visitor submissions a public instrument accepts in one UTC day. The acceptance that fills it publishes an intake-limit-reached fact, and discarding a response does not free room under it."
        , context = Some "mondo"
        }
      , -- evidence: docs/adr/mondo-bounded-context.md:111-114
        Ddd.GlossaryTerm::{
        , term = "Spent reservation"
        , definition =
            "The invitation key kept after only its response is removed. It shows the invitation was used and prevents a second attempt, and keeps no response identifier, outcome, time or reason."
        , context = Some "mondo"
        }
      , -- evidence: docs/adr/9-store-accepted-command-receipts-with-the-append.md
        Ddd.GlossaryTerm::{
        , term = "Receipt"
        , definition =
            "The record of an accepted command, claimed in the same transaction as its events, that lets a retry recover the accepted result after a lost response."
        , context = Some "mondo"
        }
      , -- evidence: docs/adr/mondo-bounded-context.md:95-106; docs/adr/17-suppress-and-hard-delete-responses-from-a-worklist.md
        Ddd.GlossaryTerm::{
        , term = "Removal"
        , definition =
            "The procedure that suppresses and then hard-deletes responses, and for erasure a respondent's invitations, for a withdrawal, an operator erasure, retention or a discard. Its audit keeps the cause, the role and the timestamps."
        , context = Some "mondo"
        }
      , -- evidence: README.md:395-399; docs/adr/mondo-bounded-context.md:97-98
        Ddd.GlossaryTerm::{
        , term = "Withdrawal"
        , definition =
            "A respondent's decision to take back their response. It is the only removal cause that changes a response's business state, and it publishes one answer-free fact."
        , context = Some "mondo"
        }
      , -- evidence: README.md:348-357
        Ddd.GlossaryTerm::{
        , term = "Erasure"
        , definition =
            "An operator-authorized removal of everything held for a subject, a link holder's invitation, or one visitor response. Instruments the person owned or drafted are preserved."
        , context = Some "mondo"
        }
      , -- evidence: README.md:359-393; docs/adr/26-let-the-owner-discard-visitor-responses-as-a-removal-cause.md
        Ddd.GlossaryTerm::{
        , term = "Discard"
        , definition =
            "The removal of visitor responses that got past the intake checks, one at a time or by submission window with a previewed count, by the owner, an agent acting for the owner, or the operator. It cannot be undone and publishes no fact."
        , context = Some "mondo"
        }
      , -- evidence: docs/adr/11-deliver-committed-facts-through-a-signed-webhook.md; domain/mondo/contract.keiro
        Ddd.GlossaryTerm::{
        , term = "Fact"
        , definition =
            "A versioned public event on channel mondo.v1, committed with the private event it reports and delivered through a signed webhook with a stable delivery id."
        , context = Some "mondo"
        }
      ]
    , verification = Some Ddd.Verification::{
      , lastReviewed = Some
          "2026-12-19 (bootstrapped from keiro-dsl; not yet reviewed)"
      , notes = Some
          "1 subdomain, 1 context, 3 aggregates, 2 reactors, 3 process managers, 1 mapping, 4 flows, 24 glossary terms; 12 REVIEW markers. No keiro process, router or workflow nodes exist, so no coordinator has a keiro implementationRef. Sources: domain/mondo.keiro-workspace, README.md, docs/initial-spec.md, docs/adr/, mondo-workers/src/Mondo/, mondo-core/src/Mondo/{Removal,Invitation,Response,Integration}."
      }
    }
