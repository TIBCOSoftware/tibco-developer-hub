# Node.js is copied from a Node image instead of Alpine's `nodejs` APK.
# Alpine only keeps the latest package revision (e.g. 24.22.3-r0 -> -r1) in its
# index, so an exact `apk add nodejs=<ver>-rN` pin breaks whenever Alpine rebuilds
# the package. A Node image tag is fixed, so the Node version only changes when
# this line changes — independent of the dx-alpine base.
# The binary is self-contained (bundles OpenSSL/ICU/libuv) and only needs
# libstdc++/libgcc from the OS. Custom CAs still work via NODE_EXTRA_CA_CERTS
# (set by the Helm chart).
# Default: the official Docker Hub node:<ver>-alpine image, pinned by the digest
# of its multi-arch index (linux/amd64 + linux/arm64) so the tag cannot drift.
# Builds with access to an internal registry mirror can override it, e.g.
#   docker build --build-arg NODE_IMAGE=<mirror>/node:24.22.3-alpine3.24 .
# Any replacement must provide /usr/local/bin/node, /usr/local/include/node and
# /opt/yarn-v* (the layout of the official image).
ARG NODE_IMAGE=node:24.22.3-alpine3.24@sha256:116b800c3754b440ee0aa3ed2f20f5bf3d99a554bfd9adeea09ea8017f6e85f5

# Node toolchain for the build stages (runs on the build platform): node binary,
# headers (so node-gyp never downloads them) and the yarn v1 launcher, which
# hands off to the repo's pinned .yarn/releases/yarn-*.cjs via yarnPath.
FROM --platform=$BUILDPLATFORM ${NODE_IMAGE} AS node-toolchain
RUN mv /opt/yarn-v* /opt/yarn

# Node runtime for the final image (target platform): only the node binary is
# copied — no npm/corepack/yarn in the runtime image.
FROM ${NODE_IMAGE} AS node-runtime

# Stage 1 - Create yarn install skeleton layer
FROM alpine:3.24.4 AS packages

WORKDIR /app
COPY package.json yarn.lock ./
COPY .yarn ./.yarn
COPY .yarnrc.yml ./
COPY backstage.json ./

COPY packages packages

# Comment this out if you don't have any internal plugins
COPY plugins plugins

RUN find packages \! -name "package.json" -mindepth 2 -maxdepth 2 -exec rm -rf {} \+

# Stage 2 - Build layer
FROM alpine:3.24.4 AS build

RUN addgroup -g 65532 -S nonroot && adduser -u 65532 -S -G nonroot nonroot

# git is required by yarn test:all below: the simple-git v4 runtime smoke test
# (scaffolder-backend-module-tibco-git-repositories) shells out to a real git.
RUN apk add --no-cache libstdc++ libgcc git \
    cairo-dev pango-dev jpeg-dev giflib-dev librsvg-dev build-base

COPY --from=node-toolchain /usr/local/bin/node /usr/local/bin/node
COPY --from=node-toolchain /usr/local/include/node /usr/local/include/node
COPY --from=node-toolchain /opt/yarn /opt/yarn
RUN ln -s /opt/yarn/bin/yarn /usr/local/bin/yarn && node --version && yarn --version
# node-gyp: use the bundled headers instead of downloading them
ENV npm_config_nodedir=/usr/local

WORKDIR /app
RUN chown -R nonroot:nonroot /app

RUN mkdir -p /home/nonroot/.yarn/berry && chown -R 65532:65532 /home/nonroot/.yarn/berry

USER nonroot

COPY --from=packages --chown=65532:65532  /app .

RUN --mount=type=cache,target=/home/nonroot/.yarn/berry/cache,sharing=locked,uid=65532,gid=65532 \
    yarn install --immutable

COPY --chown=65532:65532 . .

RUN yarn test:all
RUN yarn tsc
RUN yarn --cwd packages/backend build


RUN mkdir packages/backend/dist/skeleton packages/backend/dist/bundle \
    && tar xzf packages/backend/dist/skeleton.tar.gz -C packages/backend/dist/skeleton \
    && tar xzf packages/backend/dist/bundle.tar.gz -C packages/backend/dist/bundle

# Test-report export stage (not part of the runtime image). build-github.sh
# exports it with `--target test-reports --output type=local` so SonarQube can
# read the jest results + coverage produced by `yarn test:all` above. Fully
# cached after the main build, so the extra export costs seconds.
FROM scratch AS test-reports
COPY --from=build /app/test-report.xml /test-report.xml
COPY --from=build /app/coverage/ /coverage/

# Stage 3 - Node builder layer
FROM alpine:3.24.4 AS node-builder

RUN addgroup -g 65532 -S nonroot && adduser -u 65532 -S -G nonroot nonroot

ENV NODE_ENV=production

RUN apk add --no-cache libstdc++ libgcc \
    cairo-dev pango-dev jpeg-dev giflib-dev librsvg-dev build-base

COPY --from=node-toolchain /usr/local/bin/node /usr/local/bin/node
COPY --from=node-toolchain /usr/local/include/node /usr/local/include/node
COPY --from=node-toolchain /opt/yarn /opt/yarn
RUN ln -s /opt/yarn/bin/yarn /usr/local/bin/yarn && node --version && yarn --version
ENV npm_config_nodedir=/usr/local

WORKDIR /app
RUN chown -R nonroot:nonroot /app

RUN mkdir -p /home/nonroot/.yarn/berry && chown -R 65532:65532 /home/nonroot/.yarn/berry

USER nonroot

COPY --from=build --chown=65532:65532  /app/.yarn ./.yarn
COPY --from=build --chown=65532:65532  /app/.yarnrc.yml ./
COPY --from=build --chown=65532:65532  /app/backstage.json ./

COPY --from=build --chown=65532:65532 /app/yarn.lock /app/package.json /app/packages/backend/dist/skeleton/ ./

RUN --mount=type=cache,target=/home/nonroot/.yarn/berry/cache,sharing=locked,uid=65532,gid=65532 \
    yarn workspaces focus --all --production && yarn cache clean --all

# Stage 4 - Final layer
FROM alpine:3.24.4

RUN addgroup -g 65532 -S nonroot && adduser -u 65532 -S -G nonroot nonroot

ENV PYTHON_VERSION="~3.14"
ENV NODE_ENV=production
ENV PYTHON=/usr/bin/python3

RUN apk upgrade --no-cache

RUN apk --no-cache add git \
    libstdc++ libgcc \
    python3=$PYTHON_VERSION py3-pip \
    tini

COPY --from=node-runtime /usr/local/bin/node /usr/local/bin/node
RUN node --version

ENV VIRTUAL_ENV=/opt/venv
RUN python3 -m venv $VIRTUAL_ENV
ENV PATH="$VIRTUAL_ENV/bin:$PATH"

RUN pip3 install --upgrade pip
RUN pip3 install mkdocs-techdocs-core==1.7.1
# 1.7.1 resolves Pygments 2.21.0, pymdown-extensions 11.0.1 and mkdocs-material
# 9.7.7; these floors keep the CVE fixes explicit and guard against transitive
# resolver drift:
#   pygments            CVE-2026-4539  (-> >=2.21.0)
#   pymdown-extensions  CVE-2026-46338 (b64, fixed 10.21.3), CVE-2026-61632
#                       (MEDIUM, b64 path traversal, fixed 11.0) and CVE-2026-67422
#                       (HIGH, inline-processor ReDoS, fixed 11.0.1) (-> >=11.0.1,<12).
#                       techdocs-core 1.7.1 bumped its own pin from 10.21.3 to
#                       ==11.0.1, so the 11.x fixes are now available without
#                       breaking its pin; capped to <12 (unvalidated by 1.7.1).
#   mkdocs-material     (-> >=9.7.7,<9.8) capped to the validated 9.7 patch line so a
#                       later rebuild cannot silently drift onto an unvalidated 9.8+
#                       minor or a future major techdocs-core==1.7.1 never validated.
RUN pip3 install 'pygments>=2.21.0' 'pymdown-extensions>=11.0.1,<12' 'mkdocs-material>=9.7.7,<9.8'
# Patched setuptools (CVE-2025-47273, CVE-2026-59890); kept for mkdocs/pkg_resources.
RUN pip3 install 'setuptools>=78.1.1'

# pip is only needed at build time to populate the venv — techdocs runs the
# `mkdocs` CLI at runtime (builder/generator: local), not pip. pip's vendored
# deps (msgpack, setuptools in pip/_vendor/bom.cdx.json) trip the image scanner
# even though they are unreachable. Remove pip from BOTH places: the venv copy
# (pip3 uninstall) AND the system copy owned by the py3-pip APK package, which
# lives at /usr/lib/pythonX.Y/site-packages/pip and carries pip/_vendor. Also
# drop ensurepip's bundled wheels and purge caches. rm -rf is a backstop in
# case apk's DB does not track the files.
RUN pip3 cache purge || true; \
    pip3 uninstall -y pip || true; \
    apk del py3-pip || true; \
    rm -rf /usr/lib/python*/site-packages/pip \
           /usr/lib/python*/ensurepip \
           "$VIRTUAL_ENV"/lib/python*/site-packages/pip

WORKDIR /app

COPY package.json app-config.yaml app-config.production.yaml ./
# Copy license file
COPY LICENSE.TXT /opt/tibco/license/

RUN chown -R 65532:65532 /app
RUN chown -R 65532:65532 /tmp
USER 65532:65532

COPY --from=build --chown=65532:65532 /app/packages/backend/dist/bundle/ ./
COPY --from=node-builder --chown=65532:65532 /app/node_modules ./node_modules

# Required by the Scaffolder (isolated-vm) on Node 20+
ENV NODE_OPTIONS="--no-node-snapshot"
ENV GIT_PYTHON_REFRESH="quiet"

ENTRYPOINT ["tini", "--"]

CMD ["node", "packages/backend", "--config", "app-config.production.yaml"]
