#!/usr/bin/env bash
# split-monorepo.sh
# Splits subfolders from a monorepo → separate git repos with history
# using git filter-repo --subdirectory-filter
#
# Usage:
#   ./split-monorepo.sh
#
# Customize the variables below ↓

# ────────────────────────────────────────────────
# CONFIGURATION ───────────────────────────────────
# ────────────────────────────────────────────────

# THE BASE REPO CONTAINING MULTIPLE DIFFERENT REPO CONTENTS
MONOREPO_URL="https://github.com/git-username/base-repo.git"
# or use SSH: git@github.com:your-username/your-dev-monorepo.git

# Default branch (usually main or master)
DEFAULT_BRANCH="main"

# Array of projects to extract
# Format: "subfolder-path:repo-name:remote-url"
#   - subfolder-path: path inside monorepo (with trailing / if needed)
#   - repo-name:      short name for temp folder & messages
#   - remote-url:     full https/ssh url of the EMPTY target repo
PROJECTS=(
  "admin-panel/:admin-panel-prod:https://github.com/git-username/base-repo-admin-panel.git"
  "asset-client/:asset-client-prod:https://github.com/git-username/base-repo-asset-client.git"
  "auth-client/:auth-client-prod:https://github.com/git-username/base-repo-auth-client.git"
  "server/:server-prod:https://github.com/git-username/base-repo-server.git"
  # Add more lines here...
  # Example with different nesting:
  # "packages/core/:core-lib:https://github.com/your-org/core-lib.git"
)

# Optional: prefix for tags to avoid collisions (e.g. "frontend-v1.0")
# Leave empty if not needed
TAG_PREFIX=""

# Where to create temporary working clones
TEMP_BASE_DIR="$HOME/temp-monorepo-split"

# ────────────────────────────────────────────────
# You probably don't need to change anything below
# ────────────────────────────────────────────────

set -euo pipefail

mkdir -p "$TEMP_BASE_DIR"
cd "$TEMP_BASE_DIR" || exit 1

echo "Starting monorepo split..."
echo "Monorepo     : $MONOREPO_URL"
echo "Projects to split: ${#PROJECTS[@]}"
echo "Temp dir base: $TEMP_BASE_DIR"
echo ""

for entry in "${PROJECTS[@]}"; do
  # Split line into subfolder:shortname:remote
  IFS=':' read -r subfolder shortname remote_url <<< "$entry"

  # Clean subfolder path (remove trailing / if present for naming)
  subfolder="${subfolder%/}"
  folder_name="${subfolder##*/}"   # last part for temp folder name

  temp_dir="$TEMP_BASE_DIR/split-$shortname"

  echo "┌──────────────────────────────────────"
  echo "│ Processing project: $shortname"
  echo "│ Subfolder       : $subfolder/"
  echo "│ Target repo     : $remote_url"
  echo "└──────────────────────────────────────"

  # ─── 1. Create fresh clone ───────────────────────────────
  if [[ -d "$temp_dir" ]]; then
    echo "  Removing old temp dir..."
    rm -rf "$temp_dir"
  fi

  echo "  Cloning monorepo → $temp_dir"
  git clone --single-branch --branch "$DEFAULT_BRANCH" "$MONOREPO_URL" "$temp_dir"
  cd "$temp_dir" || exit 1

  # ─── 2. Filter only this subfolder + move to root ────────
  echo "  Running git filter-repo --subdirectory-filter $subfolder/ ..."
  git filter-repo \
    --subdirectory-filter "$subfolder/" \
    --force

  # Optional: rename tags to avoid name collisions across projects
  if [[ -n "$TAG_PREFIX" ]]; then
    echo "  Prefixing tags with $TAG_PREFIX"
    git filter-repo --tag-rename "":"$TAG_PREFIX" --force
  fi

  # ─── 3. Clean up (filter-repo usually does most of it already) ───
  git reflog expire --expire=now --all
  git gc --prune=now --aggressive 2>/dev/null || true

  # ─── 4. Push to new remote ───────────────────────────────
  echo "  Setting new origin → $remote_url"
  git remote remove origin 2>/dev/null || true
  git remote add origin "$remote_url"

  echo "  Pushing branches + tags..."
  git push -u origin --all
  git push origin --tags

  echo "  ✓ Successfully pushed $shortname"

  # ─── 5. Clean up temp dir ────────────────────────────────
  cd "$TEMP_BASE_DIR" || exit 1
  rm -rf "$temp_dir"
  echo "  Cleaned up temp directory"
  echo ""
done

echo "All done!"
echo "Summary:"
for entry in "${PROJECTS[@]}"; do
  IFS=':' read -r _ shortname remote_url <<< "$entry"
  echo "  - $shortname → $remote_url"
done

echo ""
echo "Remember to update any CI/CD, READMEs, dependencies, etc."
echo "You can now safely remove or archive the folders in the original monorepo if desired."
