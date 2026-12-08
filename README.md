# action.deploy

GitHub composite action for deploying to argoCD

## example

```yaml
deploy:
    runs-on: ubuntu-latest
    
    permissions:
      contents: read

    needs: build

    steps:
      - uses: entrecode/action.deploy@latest
        with:
          APP_ID: ${{ vars.GITOPS_APP_ID }}
          APP_PRIVATE_KEY: ${{ secrets.GITOPS_APP_PRIVATE_KEY }}
          NAMESPACE: ${{ vars.NAMESPACE }}
          NAME: ${{ vars.NAME }}
          version: ${{ needs.build.outputs.version }}
          env: ${{ needs.build.outputs.env }}
          SLACK_TOKEN: ${{ secrets.SLACK_TOKEN }} 
          SLACK_CHANNEL: ${{ vars.SLACK_CHANNEL }}
```

## inputs

Credentials: `APP_ID` and `APP_PRIVATE_KEY` must be set.

| Name               | Type     | Description                                                           |
|--------------------|----------|-----------------------------------------------------------------------|
| `APP_ID`           | String   | ID of the GitHub App `entrecode-deploy-bot` (org variable `GITOPS_APP_ID`) |
| `APP_PRIVATE_KEY`  | String   | Private key of that App (org secret `GITOPS_APP_PRIVATE_KEY`)         |
| `APP_USER_ID`      | String   | Optional: user ID of the App's bot user for the commit email (default `362003615` = `entrecode-deploy-bot[bot]`) |
| `PAT`              | String   | Deprecated and ignored (v17)                                          |
| `NAMESPACE`        | String   | Namespace of the project                                              |
| `NAME`             | String   | Name of the project                                                   |
| `SERVICES`         | String   | Comma separated list of services to deploy, can be used to use dynamic yq paths |
| `version`          | String   | Version of the project after the build process (e.g., `1.0.0-dev`)    |
| `env`              | String   | Environment of the Cluster after the build process (e.g., `stage`)    |
| `SLACK_TOKEN`      | String   | SLACK_TOKEN for Deployment Bot App in Slack                           |
| `SLACK_CHANNEL`    | String   | Name of the SLACK_CHANNEL for the slack-notifications                 |

`NAMESPACE` and `NAME` have to be defined in GitHub as action-variables. `version` and `env` are build-outputs.

With the App inputs the action creates a short-lived installation token for `entrecode/ec.argocd` only. The deploy commit in ec.argocd is authored by `entrecode-deploy-bot[bot]`; the commit message gets a `Source: <repo>@<sha>` line (linked by GitHub) and a `Co-authored-by:` trailer, so the actor shows up with avatar next to the bot in the commit list.

## dynamic yq paths

The action writes the version and the git SHA into `version.yaml` of the app (`apps/<env>/<NAMESPACE>/<name>/version.yaml` in ec.argocd). Without a path it uses `.node`, or `.service` if the app's `Chart.yaml` has a dependency `name: service` without alias.

If you want to use a different path in `version.yaml`, you can use `SERVICES` variable. Simply add your list of services as a comma separated list and add your custom path seperated by colon. For example: `cronjobA:.my.custom.path,cronjobB:.my.custom.path2`. If you omit the path for any service, the default path will be used.

## node and service chart

The keys depend on the Helm chart behind the path. The action reads the app's `Chart.yaml` and looks for the dependency whose `alias` (or `name`, if it has no alias) matches the path:

| Chart behind the path | Written keys                          |
|-----------------------|---------------------------------------|
| `service`             | `<path>.image.tag`, `<path>.gitsha`   |
| anything else         | `<path>.version`, `<path>.gitsha`     |

Examples:

- `NAME: dssv-api` with dependency `service` → `.service.image.tag`, `.service.gitsha`
- `SERVICES: hec-render:.api` with dependency `alias: api, name: service` → `.api.image.tag`, `.api.gitsha`
- `SERVICES: hec-render:.worker` with dependency `alias: worker, name: node` → `.worker.version`, `.worker.gitsha`
- `NAME: some-app` with dependency `node` or without `Chart.yaml` → `.node.version`, `.node.gitsha`

So service repos need no change when their app moves from the `node` to the `service` chart.

## tests

```bash
test/update-version.test.sh
```

Needs bash and [yq](https://github.com/mikefarah/yq) v4.
