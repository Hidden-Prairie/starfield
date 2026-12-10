# Starfield landing page

This is a standalone [Lustre](https://github.com/lustre-labs/lustre) app targeting JavaScript. The Catalog demo simulates a reducer commit in the browser and does not need a SpacetimeDB server. The full example uses Starfield on the BEAM.

From the repository root, start the development server with Gleam 1.14 or later, Erlang/OTP, and Rebar3 on your `PATH`:

```sh
cd site
gleam run -m lustre/dev start
```

Open <http://localhost:1234>. Lustre's dev tools download Bun on first use to bundle the app.

To check or build the page from `site/`:

```sh
gleam format --check src
gleam check
gleam run -m lustre/dev build
```

Serve `site/dist/` as the web root on any static host. To preview the production build locally from `site/`, run `python3 -m http.server --bind 127.0.0.1 --directory dist 8000` and open <http://localhost:8000>.
