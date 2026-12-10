# Starfield landing page

This is a standalone [Lustre](https://github.com/lustre-labs/lustre) app targeting JavaScript. The Catalog demo simulates a reducer commit in the browser and does not need a SpacetimeDB server. The full example uses Starfield on the BEAM.

From the repository root, start the development server with Gleam 1.14 or later, Erlang/OTP, Elixir/Mix, and Rebar3 on your `PATH`. The docs build uses the [package toolchain](../README.md#quickstart).

```sh
cd site
bash prepare.sh
gleam run -m lustre/dev start
```

Open <http://localhost:1234>. The Docs link opens the generated Gleam documentation. Rerun `bash prepare.sh` after editing package docs or the atlas illustration. Lustre's dev tools download Bun on first use to bundle the app.

To check or build the page from `site/`:

```sh
gleam format --check src
gleam check
bash build.sh
```

Serve `site/dist/` on any static host, including under a project path such as `/starfield/`. To preview the production build locally from `site/`, run `python3 -m http.server --bind 127.0.0.1 --directory dist 8000` and open <http://localhost:8000>.

The [Pages workflow](../.github/workflows/pages.yml) builds `site/dist/` when the site or package docs change on `main`. It publishes from `Hidden-Prairie/starfield` to <https://hidden-prairie.github.io/starfield/>. In the [organization repository’s Pages settings](https://github.com/Hidden-Prairie/starfield/settings/pages), the source under **Build and deployment** must be **GitHub Actions**. To publish manually, run the workflow from the **Actions** tab on `main`. Both the site output and the generated `/docs/` pages stay out of Git.
