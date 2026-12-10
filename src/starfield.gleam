//// Typed subscriptions and reducer calls for SpacetimeDB on the Erlang VM.
////
//// Generate `starfield_bindings` for your database schema first. Connect with
//// an event subject owned by the process driving the session, subscribe to the
//// SQL query sets you need, and wait for their snapshots and `Ready`. Use the
//// generated row accessors to read a `View`, change accessors to inspect one
//// `Transaction`, and `call_<reducer>` functions to submit typed arguments.
//// Start with the [Catalog quickstart](index.html#quickstart) or pick a pattern
//// from the [use-case guide](use-cases.html).

import gleam/erlang/process.{type Subject}
import gleam/list
import gleam/option.{type Option}
import gleam/result
import starfield/codec.{type Codec, type DecodeError, type Raw, type Value}

/// A session on the Erlang VM. Call `close` when the owning process is done.
pub type Client

/// Identifies one SQL query set within its client. Keep it to unsubscribe later.
pub type Subscription

/// Matches a locally submitted reducer to its `ReducerFinished` event.
pub type Call

/// The latest server-issued identity and token for a session.
pub type Credentials

/// An immutable copy of the subscribed rows from a single cache boundary.
pub type View

/// Effective row changes from one committed transaction. Decode them with the
/// generated table change accessors.
pub type Transaction

/// A client operation failed or could not be confirmed. Asynchronous
/// subscription rejections and reducer outcomes arrive as `Event` values.
pub type Error {
  InvalidConfig
  SchemaUnavailable
  ConnectionUnavailable
  /// Wait for `Ready` before retrying a read or submitting a new reducer.
  NotReady
  UnknownSubscription
  /// The query set was empty or contained a blank query.
  InvalidQuery
  UnknownReducer
  /// Arguments failed local validation against the schema before submission.
  InvalidArguments
  IdExhausted
  /// The client could not confirm local completion. If this follows a reducer
  /// submission, the request may already have been sent. Do not blindly retry.
  SubmissionUnknown
  Closed
}

/// Why the session disconnected. Recovery is explicit through `reconnect`.
pub type Loss {
  TransportLost
  Requested
  TimedOut
  ProtocolError
}

/// The result of a specific locally submitted reducer call.
pub type Outcome {
  /// The server committed the call and visible changes are applied to the cache.
  Committed
  /// The server rejected the call. Typed rejection details are not exposed.
  Rejected
  /// The connection dropped or the result timed out. The call may have committed.
  OutcomeUnknown
}

/// Lifecycle and transaction notifications delivered to the subject supplied
/// to `connect`.
pub type Event {
  /// The server issued credentials; initial subscriptions may still be pending.
  Connected
  /// Reads and submissions are enabled. Check each required subscription's result.
  Ready
  /// The initial snapshot for this handle was applied, even if it was empty.
  SnapshotApplied(Subscription)
  /// The server rejected this query set; the handle is no longer active.
  SubscriptionRejected(Subscription)
  /// This query set's contribution has been removed from the cache.
  Unsubscribed(Subscription)
  /// One committed transaction changed rows visible to this client.
  Changed(Transaction)
  /// Match the outcome to the handle returned by the generated reducer function.
  ReducerFinished(Call, Outcome)
  /// The cache was cleared and the session is no longer ready.
  Disconnected(Loss)
}

/// A visible change to one row. Updates pair an old and new row using the
/// table's primary key; tables without a primary key report inserts and deletes.
pub type Change(row) {
  Inserted(row)
  /// The previous row followed by its replacement.
  Updated(row, row)
  Deleted(row)
}

type RawChange {
  Added(Raw)
  Replaced(Raw, Raw)
  Removed(Raw)
}

/// Start a session against an HTTP(S) or WS(S) origin with no URL path prefix.
/// Pass a database name or identity and an optional token. An `Ok(client)` does
/// not mean the session is ready yet. Wait for `Ready` before reading or
/// submitting a reducer, and close the client when finished.
pub fn connect(
  server: String,
  database: String,
  token: Option(String),
  events: Subject(Event),
) -> Result(Client, Error) {
  start(server, database, token, fn(event) { process.send(events, event) })
}

/// Read the identity and token issued by the server, after Connected.
@external(erlang, "starfield_session", "credentials")
pub fn credentials(client: Client) -> Result(Credentials, Error)

/// Read the identity issued by the server for these credentials.
@external(erlang, "starfield_session", "identity")
pub fn identity(credentials: Credentials) -> String

/// The application decides whether and where to persist this credential.
@external(erlang, "starfield_session", "token")
pub fn token(credentials: Credentials) -> String

/// Request a SQL query set. Check for `SnapshotApplied` or
/// `SubscriptionRejected` with this handle, and wait for `Ready` before reading.
@external(erlang, "starfield_session", "subscribe")
pub fn subscribe(
  client: Client,
  queries: List(String),
) -> Result(Subscription, Error)

/// Remove one query set and wait for `Unsubscribed` for this handle. For an
/// online request, wait for `Ready` before reading again. Rows covered by
/// another handle remain visible.
@external(erlang, "starfield_session", "unsubscribe")
pub fn unsubscribe(
  client: Client,
  subscription: Subscription,
) -> Result(Nil, Error)

/// Copy an immutable view of every subscribed table at a single cache boundary.
/// Use the generated row accessors to decode it. Row order is unspecified.
/// This is the current state; to inspect one commit use its `Changed` payload.
@external(erlang, "starfield_session", "view")
pub fn view(client: Client) -> Result(View, Error)

/// End the current connection and clear readiness, retaining subscription handles.
@external(erlang, "starfield_session", "disconnect")
pub fn disconnect(client: Client) -> Result(Nil, Error)

/// Connect again using the latest credentials and reapply retained subscriptions.
/// Wait for the new snapshots and `Ready`, then take a fresh `view`.
@external(erlang, "starfield_session", "reconnect")
pub fn reconnect(client: Client) -> Result(Nil, Error)

/// Stop the session and resolve outstanding reducer calls as `OutcomeUnknown`.
/// Closing an already closed client has no effect.
@external(erlang, "starfield_session", "close")
pub fn close(client: Client) -> Nil

/// Submit a reducer using generated arguments. Prefer the typed `call_<reducer>`
/// wrapper in your generated bindings. An `Ok(call)` acknowledges local
/// submission only; match it to `ReducerFinished` for the outcome. An
/// unconfirmed call becomes `OutcomeUnknown` after ten seconds or on disconnect.
/// A late commit can still update the cache. Starfield does not replay calls.
@external(erlang, "starfield_session", "submit")
pub fn submit(
  client: Client,
  name: String,
  arguments: List(#(String, Value)),
) -> Result(Call, Error)

/// Decode a table in an immutable view. Generated bindings supply the table and codec.
pub fn rows(
  view: View,
  table: String,
  row: Codec(a),
) -> Result(List(a), DecodeError) {
  list.try_map(raw_rows(view, table), fn(raw) { codec.decode(row, raw) })
}

/// Decode a table's changes from a single committed transaction. Call the
/// generated `<table>_changes` accessor with the payload of `Changed`.
pub fn changes(
  transaction: Transaction,
  table: String,
  row: Codec(a),
) -> Result(List(Change(a)), DecodeError) {
  list.try_map(raw_changes(transaction, table), fn(change) {
    case change {
      Added(raw) -> result.map(codec.decode(row, raw), Inserted)
      Removed(raw) -> result.map(codec.decode(row, raw), Deleted)
      Replaced(old, new) -> {
        use before <- result.try(codec.decode(row, old))
        result.map(codec.decode(row, new), fn(after) { Updated(before, after) })
      }
    }
  })
}

@external(erlang, "starfield_session", "start")
fn start(
  server: String,
  database: String,
  token: Option(String),
  emit: fn(Event) -> Nil,
) -> Result(Client, Error)

@external(erlang, "starfield_session", "raw_rows")
fn raw_rows(view: View, table: String) -> List(Raw)

@external(erlang, "starfield_session", "raw_changes")
fn raw_changes(transaction: Transaction, table: String) -> List(RawChange)
