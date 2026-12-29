"""Generates the site's pages from the repository, so the site always matches the code."""

import re
from html import escape
from pathlib import Path

from mkdocs.structure.files import File

ROOT = Path(__file__).resolve().parent.parent
REPO = "https://github.com/tungbq/devops-project"

# Project folder -> workflow that verifies it
CASE_STUDIES = {
    "gitops-delivery-kubernetes": "verify-gitops-delivery.yml",
    "single-server-production-stack": "verify-single-server-stack.yml",
    "aws-ecs-fargate-terraform": "verify-aws-ecs-terraform.yml",
    "postgres-zero-downtime-migration": "verify-postgres-migration.yml",
    "ansible-secure-linux-server": "verify-secure-linux-server.yml",
    "signed-image-supply-chain": "verify-signed-images.yml",
    "azure-dotnet-container-apps": "verify-azure-dotnet.yml",
    "aks-contain-hacked-app": "verify-aks-contain-hacked-app.yml",
    "azure-sentinel-detections": "verify-sentinel-detections.yml",
    "azure-service-bus-orders": "verify-service-bus-orders.yml",
    "azure-region-failover": "verify-region-failover.yml",
    "azure-landing-zone": "verify-azure-landing-zone.yml",
    "azure-app-insights-tracing": "verify-app-insights-tracing.yml",
}

ROW = re.compile(r"^\| (\d+)\s*\| (.+?)\s*\| \[.+?\]\((.+?)\)\s*\| (.+?)\s*\| (.+?)\s*\|$", re.M)


def github_url(path):
    path = path.strip("/")
    kind = "tree" if (ROOT / path).is_dir() else "blob"
    return f"{REPO}/{kind}/main/{path}"


def case_study(name):
    text = (ROOT / "projects" / name / "README.md").read_text()
    # Relative links point at files in the repository
    text = re.sub(
        r"\]\((?!https?://|#)(?:\./)?([^)]+)\)",
        lambda m: f"]({github_url(f'projects/{name}/{m[1]}')})",
        text,
    )
    links = (
        f"[View the code]({github_url(f'projects/{name}')}){{ .md-button .md-button--primary }}\n"
        f"[See the test runs]({REPO}/actions/workflows/{CASE_STUDIES[name]}){{ .md-button }}\n"
    )
    title, body = text.split("\n", 1)
    return f"{title}\n{body.rstrip()}\n\n## See for yourself\n\n{links}"


def finished_projects():
    """Rows of the README table that are done, newest first."""
    rows = []
    for number, name, link, tags, status in ROW.findall((ROOT / "README.md").read_text()):
        if "Done" not in status:
            continue
        folder = link.removeprefix("./projects/").strip("/")
        if folder in CASE_STUDIES:
            url = f"../case-studies/{folder}/"
        else:
            url = link if link.startswith("http") else github_url(link.removeprefix("./"))
        rows.append({"name": name, "url": url, "tags": re.findall(r"`(.+?)`", tags), "number": int(number)})
    return sorted(rows, key=lambda r: -r["number"])


def all_projects():
    cards = "\n".join(
        f'<a class="project" href="{escape(p["url"])}"><strong>{escape(p["name"])}</strong>'
        f'<span>{escape(" · ".join(p["tags"]))}</span></a>'
        for p in finished_projects()
    )
    return (
        "---\nhide: [navigation, toc]\n---\n\n# All projects\n\n"
        "Every finished project, newest first. Each one has its code and instructions on GitHub.\n\n"
        f'<div class="project-list">\n{cards}\n</div>\n'
    )


def on_files(files, config):
    for name in CASE_STUDIES:
        files.append(File.generated(config, f"case-studies/{name}.md", content=case_study(name)))
    files.append(File.generated(config, "projects.md", content=all_projects()))
    return files


def on_env(env, config, files):
    env.globals["project_count"] = len(finished_projects())
    return env
