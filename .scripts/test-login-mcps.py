import contextlib
import io
import json
from pathlib import Path
import runpy
import subprocess
import unittest
from unittest.mock import patch


SCRIPT = Path(__file__).resolve().parents[1] / "dot_config/codex/session-start.d/executable_login-mcps"
HELPER = runpy.run_path(str(SCRIPT))


class LoginMcpsTest(unittest.TestCase):
    def select(self, document, response="[]", error=None):
        with (
            patch.object(Path, "read_text", return_value=json.dumps(document)),
            patch("subprocess.run", side_effect=error, return_value=subprocess.CompletedProcess(
                [], 0, stdout=response,
            )) as run,
            contextlib.redirect_stderr(io.StringIO()),
        ):
            names = HELPER["http_mcp_server_names"]()
        return names, run

    def test_only_selects_http_servers_enabled_in_codex(self):
        document = {"mcpServers": {
            "active": {"url": "https://example.com/mcp"},
            "disabled": {"url": "https://example.com/mcp"},
            "stdio": {"command": "example"},
            "unconfigured": {"url": "https://example.com/mcp"},
            "unknown-state": {"url": "https://example.com/mcp"},
            "invalid": None,
        }}
        response = json.dumps([
            {"name": "active", "enabled": True},
            {"name": "disabled", "enabled": False},
            {"name": "stdio", "enabled": True},
            {"name": "codex-only", "enabled": True},
            {"name": "unknown-state"},
            None,
        ])
        names, run = self.select(document, response)
        self.assertEqual(names, ["active"])
        self.assertEqual(run.call_args.args[0], [HELPER["CODEX_BIN"], "mcp", "list", "--json"])
        self.assertEqual(run.call_count, 1)

    def test_skips_login_when_codex_list_fails(self):
        document = {"mcpServers": {"disabled": {"url": "https://example.com/mcp"}}}
        for error in (
            FileNotFoundError(),
            subprocess.CalledProcessError(1, "codex"),
            subprocess.TimeoutExpired("codex", 10),
        ):
            with self.subTest(error=error):
                names, _ = self.select(document, error=error)
                self.assertEqual(names, [])
        for response in ("invalid json", "{}", "null"):
            with self.subTest(response=response):
                names, _ = self.select(document, response)
                self.assertEqual(names, [])

    def test_does_not_invoke_codex_without_http_candidates(self):
        for document in ({}, [], {"mcpServers": []}, {"mcpServers": {"stdio": {"command": "example"}}}):
            with self.subTest(document=document):
                names, run = self.select(document)
                self.assertEqual(names, [])
                run.assert_not_called()


if __name__ == "__main__":
    unittest.main()
