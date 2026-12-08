//// Typed subscriptions and reducer calls for SpacetimeDB on the Erlang VM.

import gleam/erlang/process.{type Subject}
import gleam/list
import gleam/option.{type Option}
import gleam/result
import starfield/codec.{type Codec, type DecodeError, type Raw, type Value}

pub type Client

pub type Subscription

pub type Call

pub type Credentials

pub type View

pub type Transaction

pub type Error {
  InvalidConfig
  SchemaUnavailable
  ConnectionUnavailable
  NotReady
  UnknownSubscription
  InvalidQuery
  UnknownReducer
  InvalidArguments
  IdExhausted
  SubmissionUnknown
  Closed
}

pub type Loss {
  TransportLost
  Requested
  TimedOut
  ProtocolError
}

pub type Outcome {
  Committed
  Rejected
  OutcomeUnknown
}

pub type Event {
  Connected
  Ready
  SnapshotApplied(Subscription)
  SubscriptionRejected(Subscription)
  Unsubscribed(Subscription)
  Changed(Transaction)
  ReducerFinished(Call, Outcome)
  Disconnected(Loss)
}

pub type Change(row) {
  Inserted(row)
  Updated(row, row)
  Deleted(row)
}

type RawChange {
  Added(Raw)
  Replaced(Raw, Raw)
  Removed(Raw)
}

/// Start a session. Wait for Ready before reading or submitting a reducer.
/// The application owns the session and should close it when finished.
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

@external(erlang, "starfield_session", "identity")
pub fn identity(credentials: Credentials) -> String

/// The application decides whether and where to persist this credential.
@external(erlang, "starfield_session", "token")
pub fn token(credentials: Credentials) -> String

/// Request a query set. Wait for its SnapshotApplied or SubscriptionRejected event.
@external(erlang, "starfield_session", "subscribe")
pub fn subscribe(
  client: Client,
  queries: List(String),
) -> Result(Subscription, Error)

/// Remove one query set. Online requests finish at Unsubscribed.
@external(erlang, "starfield_session", "unsubscribe")
pub fn unsubscribe(
  client: Client,
  subscription: Subscription,
) -> Result(Nil, Error)

/// Copy an immutable view of every subscribed table at a single cache boundary.
@external(erlang, "starfield_session", "view")
pub fn view(client: Client) -> Result(View, Error)

/// End the current connection and clear readiness, retaining subscription handles.
@external(erlang, "starfield_session", "disconnect")
pub fn disconnect(client: Client) -> Result(Nil, Error)

/// Connect again using the latest credentials and reapply retained subscriptions.
@external(erlang, "starfield_session", "reconnect")
pub fn reconnect(client: Client) -> Result(Nil, Error)

/// Stop the session and resolve all outstanding reducer calls as uncertain.
@external(erlang, "starfield_session", "close")
pub fn close(client: Client) -> Nil

/// Submit a reducer using generated arguments. Successful local submission yields
/// a call handle. The matching ReducerFinished event reports the server outcome.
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

/// Decode a table's changes from a single committed transaction.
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
