# Generated files

- Run one-off builds, test book generation, temporary libraries, emulator data and screenshots in a per-run temporary directory. Use an existing self-cleaning entry point or run the command through `scripts/with-scratch.sh` and write disposable files under `$SEAREADER_SCRATCH`. Shell and Python entry points that allocate their own directories must use an exit trap or `TemporaryDirectory`.
- Keep only the requested packages and the evidence needed to reproduce or diagnose results. Publish those to their documented output paths before cleanup. Remove the temporary directory on success, failure or interruption. If a tool cannot use temporary output, clean the directories this invocation created after it finishes.
- Keep release archives, source fixtures, user libraries, active simulator data, and results linked by the acceptance documents. Do not use a broad cleanup command such as `git clean -xfd` or purge shared SDK and dependency caches.
