# AWS DevOps Lab

A small but complete DevOps platform on AWS, built with Terraform and Docker Compose: three servers, private Git hosting, CI/CD, an artifact and Docker registry, monitoring, and an automated deploy with rollback for a WordPress plugin.

<p>
  <img src="https://skillicons.dev/icons?i=aws,terraform,docker,gitlab,prometheus,grafana,wordpress,php,bash,linux,ubuntu,git&perline=12" alt="Technologies used" />
</p>

## Goal

This is a learning lab, not a production blueprint. It answers one question: **what does the path from a `git tag` to a running, monitored website look like when you own every piece of it?**

By the end you have:

- infrastructure created from code and destroyable in one command,
- your own GitLab, artifact repository and Docker registry behind HTTPS,
- a pipeline that tests, packages, versions, publishes and deploys a WordPress plugin,
- a deploy that checks the site afterwards and **rolls back automatically** if it is broken,
- dashboards for every server and container.

![Architecture](docs/images/architecture.svg)

## Tools and why they are used

| Tool | Role in the lab | Why this tool |
|---|---|---|
| <img src="https://skillicons.dev/icons?i=aws" width="28" /> **AWS EC2 + Elastic IP** | Three Ubuntu servers | Cheap, on-demand servers. Elastic IPs are allocated outside Terraform, so public IPs and DNS survive a `terraform destroy`. |
| <img src="https://skillicons.dev/icons?i=terraform" width="28" /> **Terraform** | Creates servers, security groups, key pair | Reproducible infrastructure. `for_each` builds the similar servers from one definition; `plan` shows changes before they happen. |
| <img src="https://skillicons.dev/icons?i=docker" width="28" /> **Docker Compose** | Runs every service | One readable file per server. Identical behaviour everywhere, simple restarts and upgrades. |
| ![Caddy](https://img.shields.io/badge/Caddy-1F88C0?logo=caddy&logoColor=white) | Reverse proxy and TLS | Automatic HTTPS (Let's Encrypt) with a three-line config per site. |
| ![Let's Encrypt](https://img.shields.io/badge/Let's%20Encrypt-003A70?logo=letsencrypt&logoColor=white) | Free certificates | No cost, fully automatic renewal through Caddy. |
| <img src="https://skillicons.dev/icons?i=wordpress" width="28" /> **WordPress** + ![MariaDB](https://img.shields.io/badge/MariaDB-003545?logo=mariadb&logoColor=white) | The application that gets deployed | A realistic target: stateful, PHP, easy to check with an HTTP request. |
| <img src="https://skillicons.dev/icons?i=gitlab" width="28" /> **GitLab CE** | Git hosting and CI/CD | Source, pipelines, protected tags and variables in one self-hosted tool. Tuned to run on 4 GB of RAM. |
| **GitLab Runner** (docker executor) | Executes pipeline jobs | Every job runs in a clean container; nothing is installed on the host. |
| ![Nexus](https://img.shields.io/badge/Nexus-1B1C30?logo=sonatype&logoColor=white) | Artifact repository and private Docker registry | One place for versioned plugin zips (`raw`) and Docker images (`docker`). Releases are immutable: redeploy is disabled. |
| <img src="https://skillicons.dev/icons?i=prometheus" width="28" /> **Prometheus** + node_exporter + cAdvisor | Metrics | node_exporter measures each host, cAdvisor measures each container. Prometheus scrapes them every 30 s. |
| <img src="https://skillicons.dev/icons?i=grafana" width="28" /> **Grafana** | Dashboards | Data source is provisioned from a file, so a rebuilt server comes up ready. |
| <img src="https://skillicons.dev/icons?i=bash" width="28" /> **Bash + SSH forced command** | Deploy access | The CI key can run one script with four actions, not a shell. A leaked key cannot do more than that. |
| ![gitleaks](https://img.shields.io/badge/gitleaks-secret%20scan-2b2b2b) | Secret scanning | Keeps credentials out of the repository. |

## How the pipeline works

![Pipeline](docs/images/pipeline.svg)

A release is a Git tag such as `v1.2.3`. The `build` job refuses to continue if the version in the plugin header differs from the tag. The zip and its SHA-256 are uploaded to Nexus, a Docker image containing exactly that zip is pushed to the private registry, and the WordPress server switches to that image.

![Deploy and rollback](docs/images/rollback.svg)

After switching, the job checks HTTP 200 and the installed version. Only a version that passes is recorded as `last_good`. If the check fails, the server returns to `last_good` and the job turns red.

## Repository layout

```
terraform/       Servers, security groups, key pair, cloud-init templates
stacks/
  tools/         Nexus, Prometheus, Grafana, cAdvisor, GitLab Runner, Caddy
  gitlab/        GitLab CE and Caddy
plugin-demo/     Example plugin repository with the full .gitlab-ci.yml and Dockerfile
scripts/         Helper scripts (explained below)
docs/images/     Diagrams
```

The WordPress stack is generated on the server by `terraform/user_data.sh.tftpl`.

## Prerequisites

- An AWS account and an IAM user (CLI profile `lab`) with EC2 permissions
- Terraform ≥ 1.6, AWS CLI v2, `jq`, an SSH client
- A domain whose DNS you can edit
- About **$0.61/day** while everything is stopped and about **$4.7/day** while running (see [Costs](#costs))

## Quick start

Replace `example.com` with your domain everywhere. All names are derived from one variable (`base_domain` in Terraform, `DOMAIN` in the stack `.env` files).

**1. Key pair and Elastic IPs**

```bash
ssh-keygen -t ed25519 -f ~/.ssh/lab-key -N ""
export AWS_PROFILE=lab
./scripts/allocate-eips.sh          # prints three eipalloc-... IDs
```

**2. Create the servers**

```bash
cd terraform
cp terraform.tfvars.example terraform.tfvars   # edit: your IP, domain, email, eipalloc IDs
terraform init
terraform plan
terraform apply
terraform output dns_records                   # create these A records at your DNS provider
```

**3. Start the stacks** (run each twice: the first run creates `.env` for you to edit)

```bash
./scripts/deploy-stack.sh tools  <tools-ip>
ssh -t -i ~/.ssh/lab-key ubuntu@<tools-ip> nano /opt/tools/.env    # DOMAIN, ACME_EMAIL, GRAFANA_ADMIN_PASSWORD
./scripts/deploy-stack.sh tools  <tools-ip>

./scripts/deploy-stack.sh gitlab <gitlab-ip>
ssh -t -i ~/.ssh/lab-key ubuntu@<gitlab-ip> nano /opt/gitlab/.env # DOMAIN, ACME_EMAIL
./scripts/deploy-stack.sh gitlab <gitlab-ip>

./scripts/render-prometheus.sh <tools-ip>                         # fills in private IPs, reloads Prometheus
```

**4. Configure Nexus** (`https://nexus.example.com`; first admin password: `docker compose exec nexus cat /nexus-data/admin.password` on the tools server)

| Create | Settings |
|---|---|
| Repository `wp-artifacts` | `raw (hosted)`, deployment policy **Disable redeploy** |
| Repository `wp-images` | `docker (hosted)`, HTTP port **5000**, anonymous pull off, **Disable redeploy** |
| Realm | Activate **Docker Bearer Token Realm** |
| Anonymous access | Disable |
| Role + user `ci-publisher` | Browse, read, add, edit on both repositories |
| Role + user `wp-puller` | Browse and read on `wp-images` only |

**5. Configure GitLab** (`https://gitlab.example.com`; root password: `docker compose exec gitlab grep Password: /etc/gitlab/initial_root_password`)

1. Create a project and push the contents of `plugin-demo/` to it.
2. Settings → CI/CD → Runners → **New project runner**, copy the token, then register it:
   ```bash
   scp -i ~/.ssh/lab-key scripts/register-runner.sh ubuntu@<tools-ip>:/opt/tools/
   ssh -t -i ~/.ssh/lab-key ubuntu@<tools-ip> "cd /opt/tools && ./register-runner.sh"
   ```
3. Create the CI variables listed at the top of `plugin-demo/.gitlab-ci.yml` (the deploy-related ones are filled in step 6). Make `NEXUS_PASSWORD` masked and protected; make `DEPLOY_SSH_KEY` type **File** and protected.
4. Settings → Repository → **Protected tags**: pattern `v*`.

**6. Prepare the WordPress server for deployments**

```bash
ssh-keygen -t ed25519 -f ~/.ssh/ci-deploy -N "" -C gitlab-ci-deploy       # CI key; the private half goes into GitLab
# host key for WP_KNOWN_HOSTS (use the PRIVATE IP from `terraform output private_ips`, run through the tools server):
ssh -i ~/.ssh/lab-key ubuntu@<tools-ip> "ssh-keyscan -t ed25519 <wp-private-ip>"
```

Add the GitLab variables: `DEPLOY_SSH_KEY` (contents of `~/.ssh/ci-deploy`, type File, keep the trailing newline), `WP_KNOWN_HOSTS` (the `ssh-keyscan` line), `WP_HOST` (WordPress private IP), `SITE_URL` (`https://wp.example.com`).

Push a first tag in the plugin repository so the image exists in the registry. Its deploy job fails, which is expected because the server is not prepared yet:

```bash
git tag v0.1.0 && git push origin v0.1.0
```

Then prepare the server:

```bash
scp -i ~/.ssh/lab-key -r scripts ~/.ssh/ci-deploy.pub ubuntu@<wp-ip>:~
ssh -t -i ~/.ssh/lab-key ubuntu@<wp-ip> "cd scripts && ./setup-deploy-user.sh ~/ci-deploy.pub registry.example.com 0.1.0"
```

Finally open `https://wp.example.com`, finish the WordPress installer and activate the plugin once (deployments never activate plugins).

**7. Release**

```bash
# in the plugin repository: set "Version: 0.1.1" in mirror-sync.php, then
git add mirror-sync.php && git commit -m "Release 0.1.1" && git push
git tag v0.1.1 && git push origin v0.1.1
```

Commit and push **before** tagging: a tag points at a commit, not at your working directory.

**8. Daily use**

```bash
export LAB_DOMAIN=example.com
source scripts/lab.sh
lab-status     # state, IPs, estimated hourly cost
lab-stop       # stop containers cleanly, then power off the servers
lab-start      # power on, bring stacks up, print URLs
```

Monitoring: `ssh -i ~/.ssh/lab-key -L 9090:localhost:9090 ubuntu@<tools-ip>` then open `http://localhost:9090/targets`. Grafana is at `https://grafana.example.com`.

## Scripts, step by step

Every script has the same steps as numbered comments inside the file.

**`scripts/allocate-eips.sh`**: reserves the public IPs.
1. Loops over three names (`lab-wp`, `lab-gitlab`, `lab-tools`).
2. Calls `aws ec2 allocate-address` with a `Name` tag and keeps only the allocation ID and IP.
3. Prints them so you can paste the IDs into `terraform.tfvars`.

**`scripts/deploy-stack.sh <stack> <ip>`**: ships a Compose stack to a server.
1. Waits for `cloud-init` to finish installing Docker.
2. Streams the stack directory over SSH with `tar` (the real `.env` is never copied).
3. On first run creates `/opt/<stack>/.env` from `.env.example` and stops so you can edit it.
4. Runs `docker compose up -d` and shows the container list.

**`scripts/render-prometheus.sh <tools-ip>`**: points Prometheus at the other servers.
1. Reads the private IPs from `terraform output`.
2. Replaces the `<GITLAB_PRIVATE_IP>` and `<WP_PRIVATE_IP>` placeholders.
3. Uploads the file and sends `SIGHUP` so Prometheus reloads without a restart.

**`scripts/register-runner.sh`**: connects a Runner to GitLab (run on the tools server).
1. Loads `DOMAIN` from `.env`.
2. Reads the runner token silently (not stored in shell history).
3. Registers a Docker-executor runner.
4. Unsets the token.
5. Mounts the Docker socket into job containers so the `image` job can build.

**`scripts/setup-deploy-user.sh`**: builds the restricted deploy path (run on the WordPress server).
1. Creates the `deploy` user without a password.
2. Installs `plugin-deploy` as a root-owned file plus `/etc/plugin-deploy.conf`.
3. Adds a sudoers rule allowing `deploy` to run only that script, then validates it with `visudo -cf`.
4. Writes the CI public key to `authorized_keys` with `restrict,command="/usr/local/bin/plugin-deploy"`.
5. Logs in to the registry with the read-only user and pulls the first image.
6. Switches `docker-compose.yml` from the stock WordPress image to the lab image (a backup is kept).
7. Writes exactly one `WP_IMAGE_TAG` line into `.env`.
8. Starts the container and records the first `last_good`.

**`scripts/plugin-deploy`**: the only thing the CI key can run. Actions: `deploy <x.y.z>`, `confirm <x.y.z>`, `rollback`, `status`.
1. Re-runs itself as root through `sudo` (SSH forced commands start as `deploy`).
2. Validates every version against `^[0-9]+\.[0-9]+\.[0-9]+$` before using it.
3. `deploy`: pulls the image first (a missing image aborts before anything changes), rewrites the tag in `.env`, runs `docker compose up -d`.
4. `confirm`: stores the version as `last_good`.
5. `rollback`: sets the tag back to `last_good`.
6. `status`: prints the plugin version found in the WordPress volume.

**`scripts/backup-wp.sh`**: run on the WordPress server before risky changes.
1. Dumps the database with `mariadb-dump --single-transaction`.
2. Archives the WordPress volume read-only.
3. Lists the files and checks that the dump ends with `-- Dump completed`.

**`scripts/lab.sh`**: shell functions (`source` it).
1. `lab-status` lists instances, Elastic IPs and the estimated hourly cost.
2. `lab-stop` stops containers with a grace period (GitLab 120 s, tools 60 s, WordPress 30 s), then stops the instances and waits.
3. `lab-start` starts instances, waits for `running`, then runs `docker compose up -d` on every server. This is required: containers that were stopped explicitly do not restart on their own.

## Costs

| Item | Approx. price |
|---|---|
| t3.small / t3.medium / t3.large | $0.024 / $0.048 / $0.096 per hour |
| All three running | $0.168 per hour (about $4 per day) |
| EBS gp3, 80 GB | about $7.6 per month, even when stopped |
| 3 Elastic IPs | about $11 per month, even when stopped |
| **Everything stopped** | **about $0.61 per day** |

Prices are estimates. Check the AWS pricing pages and set an AWS Budget alert before you start.

## Security notes

- Secrets never live in this repository. Database passwords are generated on the server; `.env`, `*.tfvars` and keys are git-ignored; `gitleaks` runs on every push.
- SSH is open only to your IP. Exporters and CI SSH are open only between lab servers.
- The CI deploy key is restricted by an SSH forced command and a sudoers rule.
- Mounting `/var/run/docker.sock` into the Runner gives every CI job root-equivalent access to the tools server. Run only code you trust and mark the Runner as protected.
- Never run `docker system prune -a --volumes` on these servers: it deletes the data volumes of stopped stacks.

## Limitations

- Rollback restores code only. If a bad release changed the database schema, that change stays.
- The WordPress core lives in a Docker volume and is updated from the admin panel; only the plugin is baked into the image.
- Image tags such as `latest` are not pinned. Pin exact versions for anything beyond a lab.
- Single instance per service, no backups to external storage, no high availability.
- `plugin-demo/mirror-sync.php` is a stub that exists to demonstrate the pipeline. Replace it with your own plugin.

## License

MIT, see [LICENSE](LICENSE).
