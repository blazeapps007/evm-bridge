#!/usr/bin/env bash
# Aderyn 0.6.8, every detector, src/ only. Image audit2-tools.
R=/repo/contracts/evm-bridge/audits/2026-12-24-internal/raw; W=/ad; mkdir -p $W; cd /repo/contracts/evm-bridge; cp -r src lib foundry.toml $W/; cd $W; mkdir -p test script
export NO_COLOR=1; aderyn --version > $R/aderyn-run.txt
timeout 900 aderyn . --src src --output $R/aderyn.md --skip-update-check --no-snippets >> $R/aderyn-run.txt 2>&1; echo "exit $?" >> $R/aderyn-run.txt
