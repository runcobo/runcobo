# Built by deploy/deploy.sh from a copy of the project: shard.yml, shard.lock, src/,
# runcobo.yml, sqlc.yaml, db/migrations, public/, config/openapi/ and swagger/
# (all but the first three when present).
# Every binary is linked statically, so the final image is plain Alpine.
ARG CRYSTAL_VERSION=1.22.3

FROM crystallang/crystal:${CRYSTAL_VERSION}-alpine AS build
WORKDIR /app
COPY shard.yml shard.lock ./
RUN shards install --production --skip-postinstall --skip-executables
COPY . .
ARG WEB_MAIN=src/main.cr
ARG WORKERS=""
RUN mkdir -p /out \
 && crystal build "$WEB_MAIN" --release --no-debug --static -o /out/web \
 && for worker in $WORKERS; do \
      crystal build "${worker#*:}" --release --no-debug --static -o "/out/${worker%%:*}"; \
    done \
 && if [ -f sqlc.yaml ]; then \
      crystal build lib/runcobo/src/cli.cr --release --no-debug --static -o /out/cobo; \
    fi \
 && mkdir -p db/migrations public config/openapi swagger && touch runcobo.yml sqlc.yaml   # so the COPY lines below always find them

# cobo db migrate runs dbmate.
FROM alpine:3 AS dbmate
ARG TARGETARCH
ARG DBMATE_VERSION={{dbmate_version}}
RUN case "$TARGETARCH" in \
      amd64) digest={{dbmate_amd64}} ;; \
      arm64) digest={{dbmate_arm64}} ;; \
      *) echo "unsupported architecture: $TARGETARCH" >&2; exit 1 ;; \
    esac \
 && wget -qO /dbmate "https://github.com/amacneil/dbmate/releases/download/v${DBMATE_VERSION}/dbmate-linux-${TARGETARCH}" \
 && echo "$digest  /dbmate" | sha256sum -c - \
 && chmod 755 /dbmate

FROM alpine:3
RUN apk add --no-cache ca-certificates tzdata \
 && adduser -D -u 10001 app
WORKDIR /app
COPY --from=dbmate /dbmate /usr/local/bin/dbmate
COPY --from=build /out/ /app/bin/
COPY --from=build /app/runcobo.yml /app/sqlc.yaml /app/
COPY --from=build /app/db/migrations/ /app/db/migrations/
COPY --from=build /app/public/ /app/public/
COPY --from=build /app/config/openapi/ /app/config/openapi/
COPY --from=build /app/swagger/ /app/swagger/
# --env-file shared/production.env overrides it, e.g. RUNCOBO_ENV=staging on a staging server.
ENV RUNCOBO_ENV=production
USER 10001:10001
STOPSIGNAL SIGTERM
CMD ["/app/bin/web"]
