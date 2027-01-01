bash
#!/usr/bin/env bash
set -euo pipefail

DOCSIFY_SERVE_PATH="/usr/local/bin/docsify-serve"
DOCSIFY_FALLBACK_PATH="/usr/local/share/docsify-serve/fallback"

PORT=${PORT:-3300}
DOCS_PATH=${DOCS_PATH:-docs}

# PR #269 merge commit
DOCSIFY_VERSION="4cd97bb06299e97e07a611cdef7561dae31040d5"

echo "Activating feature 'docsify'..."
FEATURE_DIR="$(pwd)"

# Activate Node.
. /usr/local/share/nvm/nvm.sh
nvm use node

# Download the pinned Docsify CLI source.
SOURCE_DIR=$(mktemp -d)
trap 'rm -rf "${SOURCE_DIR}"' EXIT

curl -fsSL \
    "https://codeload.github.com/docsifyjs/docsify-cli/tar.gz/${DOCSIFY_VERSION}" \
    | tar -xz --strip-components=1 -C "${SOURCE_DIR}"

cd "${SOURCE_DIR}"

# Install dependencies without executing dependency lifecycle scripts.
# Dev dependencies are required for the Rollup build.
npm ci --ignore-scripts --include=dev

# Build the Docsify CLI executable.
npm run build

# Package the built CLI.
TARBALL=$(npm pack --silent --pack-destination "${SOURCE_DIR}")

# Install globally without executing dependency lifecycle scripts.
npm install --global --ignore-scripts --omit=dev \
    "${SOURCE_DIR}/${TARBALL}"

# Verify the executable.
DOCSIFY_BIN="$(command -v docsify)"

if [ ! -x "${DOCSIFY_BIN}" ]; then
    echo "ERROR: Docsify executable missing."
    exit 1
fi

echo "Installed Docsify: ${DOCSIFY_BIN}"
docsify --version

# Install fallback documentation.
mkdir -p "${DOCSIFY_FALLBACK_PATH}"
cp "${FEATURE_DIR}/fallback/index.html" \
   "${FEATURE_DIR}/fallback/README.md" \
   "${DOCSIFY_FALLBACK_PATH}/"

# Generate the runtime script.
{
    cat <<EOF
#!/usr/bin/env bash
set -euo pipefail

PORT="${PORT}"
DOCS_PATH="${DOCS_PATH}"
EOF

    cat <<'EOF'

DOCSIFY_FALLBACK_PATH="/usr/local/share/docsify-serve/fallback"

# Activate Node.
. /usr/local/share/nvm/nvm.sh
nvm use node

DOCSIFY_BIN="$(command -v docsify)"

if [ ! -x "${DOCSIFY_BIN}" ]; then
    echo "ERROR: Docsify executable not found."
    exit 1
fi

# Prepare documentation directory.
mkdir -p "${DOCS_PATH}"

if [ ! -f "${DOCS_PATH}/index.html" ]; then
    cp "${DOCSIFY_FALLBACK_PATH}"/* "${DOCS_PATH}"
fi

DOCSIFY_LOGFILE="/tmp/nohup-feature-docsify.log"
DOCSIFY_PIDFILE="/tmp/feature-docsify.pid"

# Start Docsify in a detached session.
setsid --fork bash -c '
    exec "$1" serve "$2" \
        --host 0.0.0.0 \
        --port "$3" \
        --no-open
' _ "${DOCSIFY_BIN}" "${DOCS_PATH}" "${PORT}" \
    > "${DOCSIFY_LOGFILE}" 2>&1 < /dev/null

# Wait for the HTTP server.
for attempt in {1..20}; do
    if curl --silent --fail \
        "http://127.0.0.1:${PORT}/" > /dev/null; then
        echo "🚀 Docsify started on port ${PORT}"
        exit 0
    fi

    sleep 0.5
done

echo "❌ ERROR: Docsify did not become available"
cat "${DOCSIFY_LOGFILE}"
exit 1
EOF
} > "${DOCSIFY_SERVE_PATH}"

chmod 0755 "${DOCSIFY_SERVE_PATH}"

echo "Docsify feature installed successfully."
