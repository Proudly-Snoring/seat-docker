# syntax=docker/dockerfile:1

# Same base for every stage: compiled extensions must match the runtime PHP ABI.
ARG PHP_IMAGE=php:8.4-apache-trixie

# ------------------------------------------------------------------------------
# PHP extensions - build toolchain and -dev headers stay in this stage only
# ------------------------------------------------------------------------------
FROM ${PHP_IMAGE} AS php-ext

RUN export DEBIAN_FRONTEND=noninteractive \
  && apt-get update \
  && apt-get install -y --no-install-recommends \
    $PHPIZE_DEPS \
    libzip-dev libbz2-dev libpq-dev \
    libpng-dev libjpeg62-turbo-dev libfreetype6-dev libwebp-dev \
    libgmp-dev libicu-dev \
  && rm -rf /var/lib/apt/lists/*

RUN pecl install redis \
  && docker-php-ext-configure gd --with-freetype --with-webp --with-jpeg \
  && docker-php-ext-install -j"$(nproc)" zip pdo_mysql pdo_pgsql gd bz2 gmp intl pcntl opcache \
  && docker-php-ext-enable redis \
  && rm -rf /tmp/pear

# ------------------------------------------------------------------------------
# SeAT sources - built with the real extensions so platform checks apply
# ------------------------------------------------------------------------------
FROM php-ext AS seat-core

COPY --from=composer:2 /usr/bin/composer /usr/bin/composer
ENV COMPOSER_ALLOW_SUPERUSER=1

# eveseat/seat skeleton version (packagist), distinct from the distribution `version` file
ARG SEAT_VERSION=5.0.2

# SeAT 5 requires laravel/framework ^10.0, which is EOL: every 10.x release carries
# security advisories, so Composer refuses to resolve it by default. Blocking is
# disabled (build + project config, so runtime SEAT_PLUGINS installs keep working)
# and the audit is printed for visibility. Only an upstream SeAT bump can fix this.
WORKDIR /build
COPY version /tmp/seat-version
RUN composer config --global policy.advisories.block false \
  && composer create-project "eveseat/seat:${SEAT_VERSION}" seat \
    --no-scripts --no-dev --no-ansi --no-progress --no-interaction \
  && cd seat \
  && composer config policy.advisories.block false \
  && (composer audit --locked --no-dev --no-ansi || true) \
  && composer clear-cache --no-ansi \
  && cp -n .env.example .env \
  && mv /tmp/seat-version storage/version

# ------------------------------------------------------------------------------
# Runtime image
# ------------------------------------------------------------------------------
FROM ${PHP_IMAGE} AS seat

# OS packages (runtime only)
# - networking diagnose tools
# - compression tools (composer plugin installs)
# - database / cache clients (entrypoint readiness checks)
# - shared libraries required by the compiled PHP extensions
# The base image ships $PHPIZE_DEPS (gcc, make, ...) for docker-php-ext-install: not needed at runtime.
RUN export DEBIAN_FRONTEND=noninteractive \
  && apt-get purge -y --auto-remove $PHPIZE_DEPS \
  && apt-get update \
  && apt-get install -y --no-install-recommends \
    iputils-ping dnsutils \
    zip unzip \
    mariadb-client postgresql-client redis-tools \
    libzip5 libbz2-1.0 libpq5 \
    libpng16-16t64 libjpeg62-turbo libfreetype6 libwebp7 \
    libgmp10 libicu76 \
    jq \
  && rm -rf /var/lib/apt/lists/*

# MariaDB >= 11.4 clients (trixie) require TLS by default, while the bundled
# mariadb service has none: restore the pre-trixie default for every client call
# (entrypoint readiness check, `eve:update:sde` import, ...).
RUN printf '[client]\nskip-ssl\n' > /etc/mysql/mariadb.conf.d/90-seat-client.cnf

# Compiled extensions and their ini files
COPY --from=php-ext /usr/local/lib/php/extensions/ /usr/local/lib/php/extensions/
COPY --from=php-ext /usr/local/etc/php/conf.d/ /usr/local/etc/php/conf.d/

# Composer (still needed at runtime for SEAT_PLUGINS)
COPY --from=composer:2 /usr/bin/composer /usr/bin/composer

# User and Group
RUN groupadd -r -g 200 seat && useradd --no-log-init -r -g seat -u 200 seat

# Changing default Apache port to allow rootless container exploitation
#
# If the Listen specified in the configuration file is default of 80 (or any other port below 1024),
# then it is necessary to have root privileges in order to start apache, so that it can bind to this privileged port.
# Once the server has started and performed a few preliminary activities such as opening its log files, it will launch
# several child processes which do the work of listening for and answering requests from clients. The main httpd process
# continues to run as the root user, but the child processes run as a less privileged user.
RUN sed -i 's/80/8080/g' /etc/apache2/sites-available/000-default.conf /etc/apache2/ports.conf \
  && a2enmod rewrite

COPY --from=seat-core --chown=seat:seat /build/seat /var/www/seat

# Expose only the public directory to Apache
RUN rmdir /var/www/html && \
    ln -s /var/www/seat/public /var/www/html

WORKDIR /var/www/seat

COPY --chmod=755 docker-entrypoint.sh /docker-entrypoint.sh

USER seat
EXPOSE 8080
ENTRYPOINT ["/docker-entrypoint.sh"]
