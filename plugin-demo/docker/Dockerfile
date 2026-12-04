FROM wordpress:php8.3-apache

# The plugin is baked into the image and copied into the persistent volume at container start
COPY --chown=www-data:www-data mirror-sync/ /usr/src/mirror-sync/
COPY entrypoint-sync.sh /usr/local/bin/entrypoint-sync.sh
RUN chmod +x /usr/local/bin/entrypoint-sync.sh

ENTRYPOINT ["entrypoint-sync.sh"]
CMD ["apache2-foreground"]
