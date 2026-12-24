# vex-triage

A CVE triage agent that is Claude Code and its judgement, nothing more.
Given a repository and an advisory id, Claude Code investigates the source
and the public advisories and answers with one of VEX-Bench's 12 categories,
a confidence level, evidence for and against, and questions for a reviewer.

The id is a CVE id, or the id another database gives the vulnerability: a
GitHub advisory (`GHSA-…`), a Go vulnerability database entry (`GO-…`), a
Snyk advisory (`SNYK-…`) or a Prisma Cloud id (`PRISMA-…`). Prisma Cloud
publishes no public database, so for those Claude Code works from what it
knows about the id.

## What is in here

| File | What it is |
|---|---|
| `skills/vex-triage/SKILL.md` | The instructions, as a skill that Claude Code (and Copilot CLI) can load: `/vex-triage ADVISORY-ID`. The id fills its `$ARGUMENTS`. This is the agent. |
| `triage` | Checks the id's shape, downloads the repository when given `--repo`, and runs Claude Code headless with the skill. |
| `Dockerfile` | One image for every task language: Claude Code 2.1.311, Go, Java with Maven, Node, Python. |
| `env.example` | The Bedrock settings Claude Code needs. Copy it to `.env` (git-ignored). |
| `project-context/` | Optional project notes, one file per project, written from the [template](project-context/template.md); the skill does not load them automatically. |

## Triage a repository in the container

The examples use these placeholders; set them to the repository, the
revision and the advisory you want to triage:

```sh
REPO_URL=https://github.com/OWNER/REPO
REF=COMMIT_SHA        # or a branch or tag
ADVISORY=CVE-YYYY-NNNNN
NAME=$(basename "$REPO_URL")
```

Run everything from this repository's root. Build the image (again after
every skill change) and create the env file once:

```sh
cd ~/code/vex-triage
docker build -t vex-triage .
cp env.example .env    # then add your Bedrock key
```

Check the Bedrock key. It lasts at most 12 hours; a 401 "Signature expired"
means renew it in `.env`:

```sh
docker run --rm --env-file ~/code/vex-triage/.env --entrypoint claude \
  vex-triage -p --model anthropic.claude-opus-5-5 "Reply with OK"
```

Option A: let the container download the repository (public https only):

```sh
mkdir -p ~/triage-runs-container
docker run --rm --env-file ~/code/vex-triage/.env \
  vex-triage --model anthropic.claude-opus-5-5 \
  --repo "$REPO_URL" \
  --ref "$REF" \
  "$ADVISORY" \
  | tee ~/triage-runs-container/"$NAME-$ADVISORY".jsonl \
  | jq -r 'select(.type == "result") | .result'
```

Option B: use a checkout you already have, mounted read-only (cloned as in
the skill section below):

```sh
docker run --rm --env-file ~/code/vex-triage/.env \
  -v ~/triage-runs/"$NAME":/work:ro \
  vex-triage --model anthropic.claude-opus-5-5 "$ADVISORY" \
  | tee ~/triage-runs-container/"$NAME-$ADVISORY".jsonl \
  | jq -r 'select(.type == "result") | .result'
```

- `--ref` is a branch, tag or commit; without it, the default branch as it
  is now. The repository must be a public https URL: private repositories
  would need a token inside the container, where Claude Code could read it,
  so they are not supported yet. stderr names the commit that was triaged.
- The saved `.jsonl` is Claude Code's full stream-json event log: every
  tool call, and the cost in the last `result` event, which holds the
  answer as JSON (`category`, `confidence`, `reasoning`, evidence fields).
- `.env` is ignored by git and left out of the Docker build, so the key
  never enters the image or the repository; it is passed only at
  `docker run`.
- The VEX-Bench fork builds the same image with
  `VEX_TRIAGE_SRC=<this repository> ./docker/build.sh vex-triage` and keeps
  its own copy of the settings for evaluations.
- Do not run `./triage` directly on your own machine: it starts Claude Code
  with every permission, which is why it runs only inside the container.

## Use it as a skill in your editor or terminal

The same folder works in Claude Code and in GitHub Copilot CLI, which both
read `SKILL.md` skills. Install it once:

```sh
ln -s ~/code/vex-triage/skills/vex-triage ~/.claude/skills/vex-triage    # Claude Code
ln -s ~/code/vex-triage/skills/vex-triage ~/.copilot/skills/vex-triage   # Copilot CLI
```

Get the code at the right commit:

```sh
git clone "$REPO_URL" ~/triage-runs/"$NAME"
cd ~/triage-runs/"$NAME"
git checkout "$REF"
```

Interactive: start `claude` in that folder and type the command with your
advisory id:

```
/vex-triage CVE-YYYY-NNNNN
```

You see its investigation live and approve each tool call. You can also
just ask whether an advisory affects the code and let the tool pick the
skill.

Headless: the answer only, read-only tools, no permission bypass:

```sh
claude -p "/vex-triage $ADVISORY" \
  --allowedTools "Read,Grep,Glob,WebFetch" \
  --output-format json | jq -r .result
```

Put the prompt before `--allowedTools`, or it gets swallowed as a tool name.

This runs with your own permissions on your own machine, outside the
container: the skill reads and searches code, and nothing in it needs build
tools, so deny those if asked.

## Why it is built this way

It replaces cve-you-later, a gated pipeline that split the judgement
into narrow model steps and required proof of every precondition, including
deployment facts no repository holds. On VEX-Bench those came back unknown,
and cve-you-later caught none of the exploitable Go tasks. Plain Claude Code on the
same model, investigating freely and judging the likely answer, did far
better. vex-triage started as exactly that baseline and changes one measured
step at a time; a change stays only if the evaluation holds or improves.

## How good it is

Measured with the team's VEX-Bench fork, which runs vex-triage as
`--agent vex-triage` (its README has the commands). Opus 5.5, model-default effort:

| Dataset | What it measures | Result | Cost |
|---|---|---|---|
| `vex_bench` (75 open-source tasks, 22 exploitable) | Catching real problems and avoiding false alarms | 20 to 21 of 22 caught, 4 to 6 false alarms, accuracy 0.89 to 0.93 (current skill, three runs); the first version caught 17 of 22 with 3 false alarms | about $10 a run |

When a vulnerability's impact depends on something the repository can't show,
such as configuration set at deploy time, a gateway in front of the service or
a local attacker, the current skill answers "vulnerable" and states that
condition, rather than dismissing it. That catches nearly every real problem
and leaves the deployment question to a reviewer.

## Roadmap

One change at a time. Each change is measured and stays only if the
results hold.

### Output

- **OpenVEX documents.** Turn each answer into an OpenVEX statement: the
  status and justification come from the category, the impact statement
  from the evidence. Scanners such as Trivy and Grype can read these and
  hide findings that don't affect the code.
- **KEV and EPSS ranking.** For every "vulnerable" answer, look up CISA's
  Known Exploited Vulnerabilities list and the EPSS score, and sort by
  them. This is a plain lookup, with no model call.

### Where it runs

- **CI pipelines (GitLab CI, GitHub Actions).** A job reads the scanner's
  findings for a merge request or a nightly scan and runs one container
  per advisory against the job's checkout, mounted read-only. Private
  repositories work this way without a token in the container. The job
  publishes the verdicts as a report and fails only on "vulnerable". It
  needs:
  - a reader for scanner reports (Trivy, Grype, Dependabot, Snyk) that
    turns them into advisory ids;
  - the Bedrock key as a masked CI variable;
  - a limit on runs and cost per pipeline.
- **Jira tickets.** For teams that track advisories as Jira tickets rather
  than scanner reports. A step reads the ticket, takes the advisory id and
  the repository from it, runs the triage, and posts the answer back to the
  ticket as a comment: verdict, confidence, evidence and reviewer
  questions. Triage starts when a ticket is created (a Jira webhook) or on
  a schedule over open tickets, and runs in CI or on AWS. The step holds
  the Jira token outside the container Claude Code runs in, so the agent
  still gets only the repository and the advisory id. A ticket that names
  several repositories gets one run per repository.
- **AWS.** Run the same image as ECS Fargate tasks or AWS Batch jobs. They
  take repository and advisory pairs from a queue (SQS) and write results
  to S3. An IAM role replaces the 12-hour Bedrock key. Network access is
  limited to Bedrock and the advisory sources, because Claude Code has
  every permission inside the container.
- **No repeat runs.** Skip an advisory that was already triaged at the
  same commit.

### What it can see

- **Private repositories outside CI.** A separate clone step holds the
  token, outside the container Claude Code runs in.
- **Resolved dependency trees and library sources.** These come from a
  separate step without credentials, because the triage container must
  not run `mvn` or `npm`.
- **Advisories that span several repositories.** Run once per repository;
  the worst verdict wins.

### How it is measured

- Run the current skill on the benchmark three times to see how much
  results vary between runs.
- Add more labelled data, for example mined from fix pull requests.
- Run the same skill through GitHub Copilot CLI.
