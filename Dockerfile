# One image for every language a task can be in. Claude Code needs Node; the
# other toolchains are there so it can run go, mvn or pip when it decides to.
FROM node:22-bookworm

RUN apt-get update \
 && apt-get install -y --no-install-recommends \
      git ca-certificates curl jq ripgrep python3 python3-pip maven \
 && rm -rf /var/lib/apt/lists/*

COPY --from=golang:1.26-bookworm /usr/local/go /usr/local/go
COPY --from=eclipse-temurin:21-jdk /opt/java/openjdk /opt/java/openjdk
ENV PATH=/opt/java/openjdk/bin:/usr/local/go/bin:$PATH \
    JAVA_HOME=/opt/java/openjdk

# The version VEX-Bench's Claude Code baseline was measured with.
RUN npm install -g @anthropic-ai/claude-code@2.1.311

COPY triage /opt/vex-triage/
RUN chmod 0755 /opt/vex-triage/triage

# The instructions, as a personal skill where Claude Code looks for them
# ($HOME/.claude/skills), so the repository under triage is left as it is.
ENV HOME=/tmp
COPY skills/vex-triage /tmp/.claude/skills/vex-triage

WORKDIR /work
ENTRYPOINT ["/opt/vex-triage/triage"]
