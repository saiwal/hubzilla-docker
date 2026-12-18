# Use an official PHP image as a base
FROM php:8.5-apache

# PIE (PECL replacement); a phar so it works on every arch we build
ADD --chmod=755 https://github.com/php/pie/releases/latest/download/pie.phar /usr/local/bin/pie

# Install dependencies
RUN apt-get update && apt-get install -y \
    nano vim \
    ssmtp \
    libpng-dev \
    libjpeg-dev \
    libfreetype6-dev \
    libzip-dev \
    libicu-dev \
    libgmp-dev \
    imagemagick \
    libmagickwand-dev \
    zip \
    unzip \
    mariadb-client \
    git \
    cron \
    gettext \
    && docker-php-ext-configure gd --with-freetype --with-jpeg \
    && docker-php-ext-install -j$(nproc) gd \
    && docker-php-ext-install pdo pdo_mysql zip exif intl bcmath gmp \
    && pie install imagick/imagick && docker-php-ext-enable imagick

# Copy the custom php.ini
COPY custom-php.ini /usr/local/etc/php/conf.d/uploads.ini

# Enable Apache mod_rewrite
RUN a2enmod rewrite

# Enable Apache mod_headers
RUN a2enmod headers

# The spa-live sidecar: Bun, and Apache's websocket proxy to it (see live-sidecar.sh).
# Bun has no arm/v7 build; there the hub just runs without the live layer.
RUN a2enmod proxy proxy_wstunnel \
    && case "$(dpkg --print-architecture)" in amd64|arm64) \
         curl -fsSL https://bun.sh/install | BUN_INSTALL=/usr/local bash -s bun-v1.4.5 \
         && rm -rf /root/.bun ;; esac
COPY live-sidecar.sh /usr/local/bin/hz-live

# Allow root to run git commands in www-data-owned repos (manual util/* runs via docker exec)
RUN git config --global --add safe.directory '*'

# Set working directory
WORKDIR /var/www/html

# Copy custom Apache configuration
COPY ./apache-config.conf /etc/apache2/sites-available/000-default.conf

# Copy the ssmtp template files
COPY ssmtp.conf.template /etc/ssmtp/ssmtp.conf.template
COPY revaliases.template /etc/ssmtp/revaliases.template

# Pass build arguments for ssmtp configuration
ARG SSMTP_ROOT
ARG SSMTP_MAILHUB
ARG SSMTP_AUTHUSER
ARG SSMTP_AUTHPASS
ARG SSMTP_USESTARTTLS
ARG SSMTP_FROMLINEOVERRIDE
ARG REVALIASES_ROOT
ARG REVALIASES_WWWDATA

# Set environment variables for runtime
ENV SSMTP_ROOT=${SSMTP_ROOT} \
    SSMTP_MAILHUB=${SSMTP_MAILHUB} \
    SSMTP_AUTHUSER=${SSMTP_AUTHUSER} \
    SSMTP_AUTHPASS=${SSMTP_AUTHPASS} \
    SSMTP_USESTARTTLS=${SSMTP_USESTARTTLS} \
    SSMTP_FROMLINEOVERRIDE=${SSMTP_FROMLINEOVERRIDE} \
    REVALIASES_ROOT=${REVALIASES_ROOT} \
    REVALIASES_WWWDATA=${REVALIASES_WWWDATA}

# Add Hubzilla cron job
RUN echo "* * * * * www-data cd /var/www/html; php Zotlabs/Daemon/Master.php Cron > /dev/null 2>&1" >> /etc/crontab

# Log rotation + weekly util/cleanup_* runs, avatar pruning and DB space reclaim/compression (see maintenance.sh)
COPY maintenance.sh /usr/local/bin/hz-maintenance
COPY prune-avatars.php /usr/local/bin/hz-prune-avatars
RUN echo "30 4 * * * root /usr/local/bin/hz-maintenance > /proc/1/fd/1 2>&1" >> /etc/crontab

# Add startup script
COPY startup.sh /usr/local/bin/startup.sh

# Expose port 80
EXPOSE 80

# Start cron and Apache in the foreground
CMD ["startup.sh"]

