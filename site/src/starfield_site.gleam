import gleam/int
import lustre
import lustre/attribute as a
import lustre/effect
import lustre/element.{type Element}
import lustre/element/html as h
import lustre/event

const repository = "https://github.com/paul-HPA/starfield"

const docs = "./docs/index.html"

const catalog_example = "https://github.com/paul-HPA/starfield/blob/main/examples/catalog/src/starfield_catalog.gleam"

const clone_command = "git clone https://github.com/paul-HPA/starfield.git"

const initial_quantity = 10

const quantity_change = 4

type CopyState {
  CopyIdle
  CopySucceeded
  CopyFailed
}

type Model {
  Model(quantity: Int, commits: Int, copy: CopyState, motion_paused: Bool)
}

type Msg {
  RunReducer
  ResetDemo
  CopyCommand
  CommandCopied(Bool)
  ToggleAtlasMotion
}

@external(javascript, "./clipboard.mjs", "copy")
fn copy_to_clipboard(text: String, on_result: fn(Bool) -> Nil) -> Nil

pub fn main() -> Nil {
  let app = lustre.application(init, update, view)
  let assert Ok(_) = lustre.start(app, "#app", Nil)
  Nil
}

fn init(_flags: Nil) -> #(Model, effect.Effect(Msg)) {
  #(Model(initial_quantity, 0, CopyIdle, False), effect.none())
}

fn update(model: Model, msg: Msg) -> #(Model, effect.Effect(Msg)) {
  case msg {
    RunReducer -> #(
      Model(
        ..model,
        quantity: model.quantity + quantity_change,
        commits: model.commits + 1,
      ),
      effect.none(),
    )
    ResetDemo -> #(
      Model(..model, quantity: initial_quantity, commits: 0),
      effect.none(),
    )
    CopyCommand -> #(
      model,
      effect.from(fn(dispatch) {
        copy_to_clipboard(clone_command, fn(success) {
          dispatch(CommandCopied(success))
        })
      }),
    )
    CommandCopied(success) -> #(
      Model(..model, copy: case success {
        True -> CopySucceeded
        False -> CopyFailed
      }),
      effect.none(),
    )
    ToggleAtlasMotion -> #(
      Model(..model, motion_paused: !model.motion_paused),
      effect.none(),
    )
  }
}

fn view(model: Model) -> Element(Msg) {
  h.div([a.id("top")], [
    h.a([a.class("skip-link"), a.href("#content")], [h.text("Skip to content")]),
    header(),
    h.main([a.id("content"), a.tabindex(-1)], [
      hero(model.motion_paused),
      features(),
      example(model),
      quickstart(model.copy),
    ]),
    footer(),
  ])
}

fn header() -> Element(msg) {
  h.header([a.class("site-header")], [
    h.div([a.class("wrap navigation")], [
      brand(),
      h.nav([a.aria_label("Main navigation")], [
        h.a([a.href("#features")], [h.text("Features")]),
        h.a([a.href("#example")], [h.text("Example")]),
        h.a([a.href("#quickstart")], [h.text("Quickstart")]),
        h.a([a.href(docs)], [h.text("Docs")]),
      ]),
      h.a(
        [
          a.class("button button-small button-quiet nav-source"),
          a.href(repository),
        ],
        [
          h.text("GitHub"),
          glyph("↗"),
        ],
      ),
    ]),
  ])
}

fn brand() -> Element(msg) {
  h.a([a.class("brand"), a.href("#top")], [
    h.img([a.src("./starfield-icon.webp"), a.alt(""), a.width(36), a.height(27)]),
    h.text("Starfield"),
  ])
}

fn hero(motion_paused: Bool) -> Element(Msg) {
  let still_orbit = "./orbit-still.svg"
  let orbit_src = case motion_paused {
    True -> still_orbit
    False -> "./orbit.svg"
  }
  let motion_label = case motion_paused {
    True -> "Play motion"
    False -> "Pause motion"
  }
  h.section([a.class("wrap hero"), a.aria_labelledby("hero-title")], [
    h.div([a.class("hero-copy")], [
      h.p([a.class("eyebrow hero-tag")], [
        h.span([a.class("signal"), a.aria_hidden(True)], []),
        h.text("Gleam × SpacetimeDB"),
      ]),
      h.h1([a.id("hero-title")], [
        h.text("Real-time data."),
        h.br([]),
        h.span([a.class("hero-accent")], [h.text("Gleam types.")]),
      ]),
      h.p([a.class("hero-description")], [
        h.text(
          "Starfield is an unofficial SpacetimeDB client for Gleam on the BEAM. Generate typed bindings, subscribe to rows, and call reducers with compiler-checked arguments.",
        ),
      ]),
      h.div([a.class("actions")], [
        h.a([a.class("button button-primary"), a.href("#quickstart")], [
          h.text("Get started"),
          glyph("→"),
        ]),
        h.a([a.class("button button-quiet"), a.href("#example")], [
          h.text("Try the demo"),
          glyph("↓"),
        ]),
      ]),
      h.p([a.class("eyebrow hero-meta")], [
        h.text("Open source"),
        glyph("/"),
        h.text("Erlang / OTP"),
      ]),
    ]),
    h.figure([a.class("atlas")], [
      h.div([a.class("atlas-canvas")], [
        h.div([a.class("atlas-heading"), a.aria_hidden(True)], [
          h.text("STAR ATLAS"),
          h.span([], [h.text("SF–01")]),
        ]),
        h.picture([], [
          h.source([
            a.media("(prefers-reduced-motion: reduce)"),
            a.srcset(still_orbit),
          ]),
          h.img([a.src(orbit_src), a.alt(""), a.width(620), a.height(440)]),
        ]),
      ]),
      h.figcaption([a.class("eyebrow atlas-caption")], [
        h.span([], [h.text("Fig. 01 / Data in orbit")]),
        h.button(
          [
            a.class("atlas-motion"),
            a.type_("button"),
            event.on_click(ToggleAtlasMotion),
          ],
          [h.text(motion_label)],
        ),
      ]),
    ]),
  ])
}

fn features() -> Element(msg) {
  h.section(
    [
      a.id("features"),
      a.class("feature-band"),
      a.aria_labelledby("features-title"),
    ],
    [
      h.div([a.class("wrap")], [
        h.h2([a.id("features-title"), a.class("sr-only")], [
          h.text("Starfield features"),
        ]),
        h.ul([a.class("feature-grid")], [
          feature(
            "01",
            "schema",
            "Generate typed bindings",
            "Turn a saved database schema into Gleam types, row accessors, and reducer functions.",
          ),
          feature(
            "02",
            "rows",
            "Subscribe and read locally",
            "Subscribe with SQL and read an immutable snapshot. Get a batch of visible row changes with each commit.",
          ),
          feature(
            "03",
            "reducers",
            "Call reducers with confidence",
            "Let the compiler check reducer arguments, then match each call to its server outcome.",
          ),
        ]),
      ]),
    ],
  )
}

fn feature(
  number: String,
  icon: String,
  title: String,
  detail: String,
) -> Element(msg) {
  h.li([a.class("feature")], [
    h.div([a.class("feature-label eyebrow"), a.aria_hidden(True)], [
      h.span([a.class("feature-icon " <> icon)], []),
      h.text("/ " <> number),
    ]),
    h.h3([], [h.text(title)]),
    h.p([], [h.text(detail)]),
  ])
}

fn example(model: Model) -> Element(Msg) {
  h.section(
    [
      a.id("example"),
      a.class("wrap content-section"),
      a.aria_labelledby("example-title"),
    ],
    [
      section_intro(
        "01 / Interactive example",
        "From reducer to row.",
        "Try a simulated inventory update from the Catalog example. A reducer adds four to the paper quantity, and the local view reflects the commit.",
        "example-title",
      ),
      h.div([a.class("example-grid")], [code_panel(), demo_panel(model)]),
      h.a([a.class("text-link example-link"), a.href(catalog_example)], [
        h.text("Read the runnable Catalog example"),
        glyph("↗"),
      ]),
    ],
  )
}

fn code_panel() -> Element(msg) {
  h.div([a.class("panel code-panel")], [
    h.div([a.class("panel-bar")], [
      h.span([a.class("file-name")], [
        glyph("⌘"),
        h.text("starfield_catalog.gleam"),
      ]),
      h.span([a.class("panel-label")], [h.text("Gleam")]),
    ]),
    h.pre([a.tabindex(0), a.aria_label("Catalog code excerpt")], [
      h.code([], [
        colored("comment", "// After SnapshotApplied and Ready\n"),
        colored("keyword", "let assert Ok"),
        h.text("(call) =\n  "),
        h.text("catalog."),
        colored("function", "call_assign_quantity"),
        h.text("(\n    client, "),
        colored("literal", "1"),
        h.text(", old_quantity + "),
        colored("literal", "4"),
        h.text(",\n  )\n\n"),
        colored("comment", "// Wait for ReducerFinished(call, Committed)\n"),
        colored("keyword", "let assert Ok"),
        h.text("(view) = starfield."),
        colored("function", "view"),
        h.text("(client)\n"),
        colored("keyword", "let assert Ok"),
        h.text("(rows) = catalog."),
        colored("function", "item_rows"),
        h.text("(view)"),
      ]),
    ]),
  ])
}

fn colored(style: String, value: String) -> Element(msg) {
  h.span([a.class(style)], [h.text(value)])
}

fn demo_panel(model: Model) -> Element(Msg) {
  let quantity = int.to_string(model.quantity)
  let status = case model.commits {
    0 -> "Snapshot applied. Ready to run a reducer."
    commits ->
      "Commit #"
      <> int.to_string(commits)
      <> " · Paper quantity "
      <> int.to_string(model.quantity - quantity_change)
      <> " → "
      <> quantity
  }
  h.div([a.class("panel demo-panel")], [
    h.div([a.class("panel-bar")], [
      h.span([a.class("file-name")], [
        glyph("◈"),
        h.text("Local view · Catalog"),
      ]),
      h.span([a.class("panel-label simulated")], [h.text("Simulation")]),
    ]),
    h.div([a.class("demo-body")], [
      h.dl([a.class("inventory-row")], [
        h.div([], [
          h.dt([], [h.text("Item · ID 1")]),
          h.dd([], [h.text("Paper")]),
        ]),
        h.div([a.class("inventory-count")], [
          h.dt([], [h.text("Quantity")]),
          h.dd([a.id("quantity")], [h.text(quantity)]),
        ]),
      ]),
      h.p([a.class("demo-status"), a.role("status")], [
        h.span([a.class("signal"), a.aria_hidden(True)], []),
        h.text(status),
      ]),
      h.div([a.class("actions demo-actions")], [
        h.button(
          [
            a.type_("button"),
            a.class("button button-primary"),
            event.on_click(RunReducer),
          ],
          [glyph("▸"), h.text("Run reducer (+4)")],
        ),
        h.button(
          [
            a.type_("button"),
            a.class("button button-quiet"),
            event.on_click(ResetDemo),
          ],
          [h.text("Reset demo")],
        ),
      ]),
    ]),
  ])
}

fn section_intro(
  label: String,
  title: String,
  detail: String,
  id: String,
) -> Element(msg) {
  h.div([a.class("section-intro")], [
    h.p([a.class("eyebrow section-label")], [h.text(label)]),
    h.h2([a.id(id)], [h.text(title)]),
    h.p([a.class("section-description")], [h.text(detail)]),
  ])
}

fn quickstart(copy: CopyState) -> Element(Msg) {
  let feedback = case copy {
    CopyIdle -> ""
    CopySucceeded -> "Command copied."
    CopyFailed -> "Could not copy. Select the command to copy it manually."
  }
  h.section(
    [
      a.id("quickstart"),
      a.class("quickstart"),
      a.aria_labelledby("quickstart-title"),
    ],
    [
      h.div([a.class("wrap quickstart-grid content-section")], [
        section_intro(
          "02 / Quickstart",
          "Run it locally.",
          "Clone Starfield, then follow the quickstart to run a local SpacetimeDB instance, generate the bindings, and run the Catalog example on the BEAM.",
          "quickstart-title",
        ),
        h.div([a.class("quickstart-command")], [
          h.div([a.class("command-bar panel")], [
            h.pre([a.tabindex(0), a.aria_label("Clone command")], [
              h.code([], [colored("comment", "$ "), h.text(clone_command)]),
            ]),
            h.button(
              [
                a.type_("button"),
                a.class("button button-small button-quiet"),
                event.on_click(CopyCommand),
                a.aria_label("Copy clone command"),
              ],
              [
                h.text(case copy {
                  CopySucceeded -> "Copied"
                  _ -> "Copy"
                }),
              ],
            ),
          ]),
          h.p([a.class("copy-status"), a.role("status")], [h.text(feedback)]),
          h.div([a.class("actions quickstart-links")], [
            h.a(
              [
                a.class("button button-primary"),
                a.href(docs <> "#quickstart"),
              ],
              [h.text("Full quickstart"), glyph("↗")],
            ),
            h.a(
              [
                a.class("text-link"),
                a.href(repository <> "/tree/main/examples"),
              ],
              [h.text("Browse examples"), glyph("↗")],
            ),
          ]),
        ]),
      ]),
    ],
  )
}

fn footer() -> Element(msg) {
  h.footer([a.class("site-footer")], [
    h.div([a.class("wrap footer-row")], [
      brand(),
      h.p([], [
        h.text("Built with "),
        h.a([a.href("https://github.com/lustre-labs/lustre")], [
          h.text("Lustre"),
        ]),
        h.text(" · "),
        h.a([a.href("https://github.com/sponsors/hayleigh-dot-dev")], [
          h.text("Sponsor Lustre"),
        ]),
      ]),
      h.a([a.class("text-link"), a.href(repository <> "/blob/main/LICENSE")], [
        h.text("The Unlicense"),
        glyph("↗"),
      ]),
    ]),
  ])
}

fn glyph(value: String) -> Element(msg) {
  h.span([a.class("glyph"), a.aria_hidden(True)], [h.text(value)])
}
