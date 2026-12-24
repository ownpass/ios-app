#!/bin/sh
# Runs the tests of OwnPassCore in Docker, with a limit so that the computer stays usable.
# The test vectors are read from ../docs (the ownpass/spec repository).
set -eu
cd "$(dirname "$0")"
docker build -t ownpass-ios-test - < Dockerfile
docker run --rm --cpus 4 --memory 8g --user "$(id -u):$(id -g)" -e HOME=/tmp \
    -v "$PWD/..:/work" -w "/work/$(basename "$PWD")/Core" ownpass-ios-test \
    swift test -j 4 "$@"
