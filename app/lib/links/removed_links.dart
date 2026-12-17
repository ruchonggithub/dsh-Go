/// Which of the app's optional halves this build offers.
///
/// The switches below are build-time constants: they say where the app may
/// talk, not what it offers. What a person sees is controlled at runtime by
/// 精简模式 (`state/slim_mode_state.dart`).
///
/// What stays on regardless, because the app does not work without it:
/// - the model provider the person configures (DeepSeek or their own endpoint);
/// - GitHub releases, the only source updates are checked against;
/// - a DSH Remote server the person adds by address themselves.
library;

/// The forum (`forum.dshtui.com`) and the workshop/plugin market that signs in
/// through it.
///
/// Off in this build: no requests to the forum host. The code stays, so
/// setting this to true is all a build needs to bring it back.
const bool forumEnabled = false;

/// The workshop (plugin market uploads, companion packages). Requires
/// [forumEnabled]: authorisation is an assertion about a forum account.
const bool workshopEnabled = forumEnabled;

/// The project's own copy of the release files and its beta channel. Off: the
/// update checker asks GitHub only.
const bool projectUpdateHostsEnabled = false;

/// The hosted DSH Remote server offered as a default. Off: a Remote host is
/// added by typing its address.
const bool hostedRelayServerEnabled = false;

/// The anonymous usage counters. Kept as a default but still a setting the
/// person controls; this constant only says whether the feature is offered.
const bool usageStatsEnabled = true;
