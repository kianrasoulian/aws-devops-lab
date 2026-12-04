# Plugin demo repository

Push the contents of this directory to a GitLab project. It is the repository the pipeline runs on.

- `mirror-sync.php`: stub plugin. The `Version:` header must equal the release tag (without the `v`).
- `.gitlab-ci.yml`: lint, build zip, publish to Nexus, build image, deploy with smoke test and rollback.
- `docker/`: Dockerfile and entrypoint that bake the plugin into the WordPress image and copy it into the persistent volume at container start.
- `.gitattributes`: keeps CI files and `docker/` out of the plugin zip.

Release:

```bash
# set "Version: X.Y.Z" in mirror-sync.php
git add mirror-sync.php && git commit -m "Release X.Y.Z" && git push
git tag vX.Y.Z && git push origin vX.Y.Z
```

To test the rollback, add `throw new RuntimeException('deploy test');` below the header, bump the version and tag it. The deploy job turns red and the site returns to the last confirmed version.
