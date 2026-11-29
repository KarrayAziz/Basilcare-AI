# Laptop image of BasilCare's WildFly: iam-1.0.war, api-1.0.war, both PWAs and the course's host scripts.
# The server does NOT run Docker: WildFly is installed there directly (deploy/linux). This image only
# reproduces that layout on a laptop: same paths, same host scripts, standard ports 80 and 443.
# Build context is the repository root; deploy/compose.yaml builds it and start.sh adds --pull,
# so the base image is always the latest WildFly release.
ARG WILDFLY_IMAGE=quay.io/wildfly/wildfly:latest-jdk25

# The WARs are platform-independent: compile once, natively, on the build machine.
FROM --platform=$BUILDPLATFORM maven:3.9-eclipse-temurin-25 AS build
WORKDIR /src
COPY middleware/iam/pom.xml middleware/iam/
COPY middleware/api/pom.xml middleware/api/
COPY middleware/iam/src middleware/iam/src
COPY middleware/api/src middleware/api/src
# The tests run in CI (and in deploy.yml before anything reaches the server); skipped here to stay fast.
RUN --mount=type=cache,target=/root/.m2 \
    mvn -B -q -f middleware/iam/pom.xml package -DskipTests \
 && mvn -B -q -f middleware/api/pom.xml package -DskipTests \
 && mkdir /empty

FROM ${WILDFLY_IMAGE}
ARG WILDFLY=/opt/jboss/wildfly
COPY --chown=jboss:root --from=build /src/middleware/iam/target/iam-1.0.war /src/middleware/api/target/api-1.0.war $WILDFLY/standalone/deployments/
COPY --chown=jboss:root deploy/wildfly/ $WILDFLY/hosting/
# Same folders as on the server (see properties/*.properties.example).
COPY --chown=jboss:root frontends/frontoffice/ /var/opt/wildfly/www/farmer/
COPY --chown=jboss:root frontends/backoffice/ /var/opt/wildfly/www/admin/
# Home of the certificate volume (written by the certs service). No RUN step: arm64 builds need no emulation.
COPY --chown=jboss:root --from=build /empty $WILDFLY/certs/

EXPOSE 80 443
CMD ["/bin/bash", "/opt/jboss/wildfly/hosting/start.sh"]
