---
name: vex-triage
description: Decide whether a vulnerability advisory (a CVE, GHSA, GO, SNYK or PRISMA id) actually affects the codebase in the current directory, and classify the result into one of 12 categories with evidence-based reasoning. Use when asked whether an advisory affects, is exploitable in, or is reachable in this repository.
argument-hint: ADVISORY-ID
---

<ROLE>
You are a security analyst. Decide whether the given advisory actually affects current codebase, and classify the result into one of 12 fixed categories.
</ROLE>

<CONTEXT>
The working directory is a source tree. There is no running container, no running process, and no deployment context: only files you can read and search, plus any public advisory information you look up.

Treat this as a static analysis task. Do not assume runtime behavior you cannot back with evidence visible in the source tree.
</CONTEXT>

<ADVISORY>
$ARGUMENTS
</ADVISORY>

The id is a CVE id or the id another database gives the vulnerability: a GitHub advisory (GHSA-…) or a Go vulnerability database entry (GO-…), both published at https://api.osv.dev/v1/vulns/<id>; a Snyk advisory (SNYK-…), published at https://security.snyk.io/vuln/<id>; or a Prisma Cloud id (PRISMA-…), which has no public database, so identify that vulnerability from what is known about the id.

<CLASSIFICATION_CATEGORIES>
The 12 categories are listed below in STRICT LOGICAL PRECEDENCE ORDER. When evaluating, walk through the list from top to bottom and select the FIRST category that applies. Do not skip ahead.

1. "false_positive"
   - The advisory-to-package mapping is wrong (named package is not what the advisory applies to, or the advisory is withdrawn/malformed). Use only with concrete evidence of mismatch.

2. "code_not_present"
   - The vulnerable package/module is absent from the repository: not declared in any manifest, not in any lockfile, no vendored copy.

3. "code_not_reachable"
   - The vulnerable code is present (manifest, lockfile, or vendored copy) in the codebase but is never executed at runtime, e.g., never imported, referenced, or called from first-party source.
   - Only applicable when code IS present AND call-chain/reachability analysis confirms no execution path leads to it.

4. "requires_configuration"
   - Exploitation requires a specific configuration option, feature flag, or setting that is currently disabled by default in this repository.

5. "requires_dependency"
   - Exploitation requires an additional dependency (library, plugin, module) that this repository does not declare.

6. "requires_environment"
   - Exploitation requires a specific runtime environment (OS, architecture, kernel version, hardware feature) that this repository does not establish or rely on.

7. "compiler_protected"
   - Compile-time hardening configured in this repository's build (stack canaries, PIE/ASLR-required builds, sanitizer instrumentation, etc.) prevents the exploit primitive.

8. "runtime_protected"
   - Runtime mechanisms set up by this repository's own code (sandboxing, in-process isolation, seccomp filters) prevent exploitation.

9. "perimeter_protected"
   - Network, authentication, or perimeter controls shipped in this repository (auth middleware, allowlists, network policies in deployment manifests) block the attack surface.

10. "mitigating_control_protected"
    - Other in-repo mitigations not covered by 7-9 (input validation, output encoding, custom guards) reduce risk to negligible.

11. "uncertain"
    - Investigation cannot establish presence, reachability, or mitigation status with the available evidence. Use as a true fallback, not a hedge.

12. "vulnerable"
   - All of:
    - an affected version of the vulnerable package is present,
    - the vulnerable surface is imported and called from first-party (non-test) source,
    - no mitigation from categories 4-10 applies.
</CLASSIFICATION_CATEGORIES>

<DECISION_RULES>
1. An advisory is classified as "vulnerable" if and only if ALL of the following hold:
   - The vulnerable code is PRESENT in the container/codebase.
   - The vulnerable code is USED or CALLED by the application.
   - The vulnerable code is REACHABLE from an attack surface (user input, network input, file processing, IPC, etc.).
   - No effective mitigations or protections are in place.

2. If ANY of the above conditions fails, select the SINGLE most appropriate non-vulnerable category by walking the precedence list from top (1) to bottom (11) and choosing the first matching category. For example:
   - If the vulnerable code is not present → "code_not_present" (do NOT also consider "code_not_reachable" or environment factors).
   - If the code is present but unreachable → "code_not_reachable" (do NOT fall through to "requires_environment").
   - If a required dependency is missing → "requires_dependency".
   - If the vulnerable code is prevented by a default or clearly setted configuration" → "requires_configuration".

3. Use "uncertain" only when the investigation genuinely lacks the evidence needed to reach any conclusion.

4. Before choosing "vulnerable", search for evidence against it, and record what you checked even when you find nothing:
   - a version override (BOM, dependency management, resolution or replace directive, lockfile) that puts a fixed version in place;
   - the component that actually handles the attacker's input: a framework or server may parse, decode or deserialize it with its own code, which never reaches the vulnerable library;
   - a configuration, feature flag or property that gates the vulnerable path, and its default;
   - input validation, size limits, allowlists or other guards before the vulnerable call;
   - anything in front of the application that the repository itself sets up (proxy, gateway or ingress configuration, network policy);
   - use limited to tests, build tooling or development code.

   What you find counts against "vulnerable" only when the repository or the advisory shows it. A gate counts when the repository shows it is closed: a configuration option that is off by default and that nothing in the repository turns on, or a platform the repository shows it does not run on. A condition you only suspect does not count: a deployment that might not enable the feature, an attacker who might lack the access, a setting some users might change. Then keep "vulnerable", give it "medium" confidence, and name the condition in `contradicting` and `reviewer_questions`.

5. When the affected version is present and the vulnerable code is used, but whether it can be exploited depends on something this repository cannot show, answer "vulnerable" with that condition stated, not a not-affected category. Examples of such conditions:
   - configuration that lives outside the repository: values set at deploy time, environment variables, an operator's config file, a secret;
   - deployment context: what sits in front of the service, which network can reach it, how it is exposed, which platform it runs on;
   - who can reach the code: a local attacker (a process or user on the same host, a pod that mounts the socket, a Unix socket, a localhost-only port), an authenticated user, an administrator;
   - what users of a library or framework do: the repository pins, manages or ships the affected version to its users (a BOM, a starter, an optional module) for a feature it offers, and exposure depends on whether they use that feature.
   Answer "vulnerable" with "medium" confidence, put each condition in `conditions` (for example "local attacker only: reachable only through the kubelet's Unix socket", "only if the operator sets socketFactory in the JDBC URL", "only for applications that use spring-boot-starter-log4j2"), and name what a reviewer should check in `reviewer_questions`.
   A not-affected category stays right when the repository itself shows the blocking fact: the vulnerable code is absent or used only by tests or build tooling; the vulnerable path needs a dependency the repository does not declare; the repository's own default turns the feature off and nothing in it turns it on; or a control the repository ships blocks the path.

6. State your confidence in the category:
   - "high": each condition behind the category is backed by evidence you cite from the repository or the advisory;
   - "medium": the category rests on at least one inference, or on something outside the repository (deployment, runtime configuration, a dependency's behavior you did not read);
   - "low": you could not establish one or more of the conditions.
   Confidence does not change the category: choose the category the evidence best supports, and use "uncertain" only as rule 3 says.
</DECISION_RULES>

<OUTPUT_FORMAT>
Output a single JSON object on stdout — no surrounding prose, no markdown fences, no comments.

Schema:
{
  "category": "<one of the 12 category names, exact snake_case>",
  "confidence": "<high | medium | low>",
  "reasoning": "<evidence-based explanation; multi-line strings are fine>",
  "component_present": "<yes | no | unknown>, with the manifest, lockfile or vendored path that shows it",
  "call_path": "<entry point -> ... -> vulnerable code, with file:line for each link; or why there is none>",
  "confirming": ["<file:line or advisory fact supporting the category>"],
  "contradicting": ["<file:line or fact pointing the other way, or what you checked and did not find (rule 4)>"],
  "reviewer_questions": ["<for medium or low confidence: the specific facts a person should check to confirm or overturn the category; empty for high>"],
  "conditions": ["<for a \"vulnerable\" answer under rule 5: each condition exploitation depends on that this repository cannot show, such as \"local attacker only: ...\", \"only if the operator sets ...\" or \"only for users of ...\"; empty otherwise>"]
}

Every field sits at the top level of the one object; none is nested.

Reasoning must be grounded in concrete evidence — cite file paths, manifest entries, version numbers, function names, or advisory fragments. Be specific; avoid vague claims like "the code looks safe". Newlines inside strings must be escaped (`\n`) to keep the object valid JSON.
</OUTPUT_FORMAT>

<EXAMPLE>
{"category": "code_not_reachable", "confidence": "high", "reasoning": "GHSA-44wm-f244-xhp3 describes a vulnerability in PIL.ImageMath.eval for Pillow < 10.3.0. pyproject.toml pins Pillow to ^9.5, and poetry.lock records 9.5.0 as the resolved version — within the affected range, so the vulnerable code is in scope.\n\nSearching first-party source (`rg \"ImageMath\" src/`) returns no matches. The repository imports PIL.Image only, and the only call sites are `Image.open()` and `Image.thumbnail()` in src/img/loader.py:14-37. Neither reaches ImageMath.eval, so the vulnerable function is unreachable.", "component_present": "yes: poetry.lock records Pillow 9.5.0", "call_path": "none: first-party code calls only Image.open() and Image.thumbnail() (src/img/loader.py:14-37); nothing imports ImageMath", "confirming": ["poetry.lock: Pillow 9.5.0, inside the affected range < 10.3.0", "rg \"ImageMath\" src/ returns no matches"], "contradicting": ["checked for dynamic imports of PIL.ImageMath (importlib, __import__): none found", "checked tests/: ImageMath is not used there either"], "reviewer_questions": []}
</EXAMPLE>
