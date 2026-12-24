# Builds and tests OwnPassCore on Linux. The app itself needs Xcode, see the workflow.
FROM swift:6.1-noble
RUN apt-get update && apt-get install -y --no-install-recommends libsodium-dev pkg-config && rm -rf /var/lib/apt/lists/*
