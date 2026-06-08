# Constitution III: bounded load. The container's resource ceiling is set in
# docker-compose.yml (cpus: 1.5, memory: 512M). stress-ng knobs in
# scenarios/*.sh are absolute integers/bytes — never host-relative.
FROM alpine:3.19

RUN apk add --no-cache stress-ng

LABEL com.newrelic.containerName="compound-alert-target" \
      com.gameday.role="target"

CMD ["sleep", "infinity"]
