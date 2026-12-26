import contextlib
import fcntl
import io
import json
from pathlib import Path
import runpy
import subprocess
import tempfile
import unittest
from unittest.mock import Mock, patch


SCRIPT = Path(__file__).resolve().parents[1] / "dot_config/codex/session-start.d/executable_login-mcps"
HELPER = runpy.run_path(str(SCRIPT))
GLOBALS = HELPER["main"].__globals__


class LoginMcpsTest(unittest.TestCase):
    def select(self, document, response="[]", error=None):
        with (
            patch.object(Path, "read_text", return_value=json.dumps(document)),
            patch("subprocess.run", side_effect=error, return_value=subprocess.CompletedProcess(
                [], 0, stdout=response,
            )) as run,
            contextlib.redirect_stderr(io.StringIO()),
        ):
            names = HELPER["http_mcp_servers"]()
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
        self.assertEqual(names, {"active": "https://example.com/mcp"})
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
                self.assertEqual(names, {})
        for response in ("invalid json", "{}", "null"):
            with self.subTest(response=response):
                names, _ = self.select(document, response)
                self.assertEqual(names, {})

    def test_does_not_invoke_codex_without_http_candidates(self):
        for document in ({}, [], {"mcpServers": []}, {"mcpServers": {"stdio": {"command": "example"}}}):
            with self.subTest(document=document):
                names, run = self.select(document)
                self.assertEqual(names, {})
                run.assert_not_called()


class LoginProtectionTest(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)
        self.cache = self.root / "success.json"
        self.failures = self.root / "failures.json"
        self.lock = self.root / "login.lock"
        settings = patch.dict(GLOBALS, {
            "CACHE_PATH": self.cache,
            "FAILURE_CACHE_PATH": self.failures,
            "LOCK_PATH": self.lock,
        })
        settings.start()
        self.addCleanup(settings.stop)
        stderr = contextlib.redirect_stderr(io.StringIO())
        stderr.__enter__()
        self.addCleanup(stderr.__exit__, None, None, None)

    def run_main(self, now=10000, reachable=True, ok=True):
        probe = Mock(return_value=reachable)
        login = Mock(return_value=("internal", ok, ""))
        cleanup = Mock()
        with (
            patch.dict(GLOBALS, {
                "http_mcp_servers": lambda: {"internal": "https://example.com/mcp"},
                "server_reachable": probe,
                "login": login,
                "close_oauth_callback_tabs": cleanup,
            }),
            patch("time.time", return_value=now),
        ):
            self.assertEqual(HELPER["main"](), 0)
        return probe, login, cleanup

    def test_unreachable_server_never_opens_browser_and_enters_cooldown(self):
        probe, login, cleanup = self.run_main(reachable=False)
        probe.assert_called_once_with("https://example.com/mcp")
        login.assert_not_called()
        cleanup.assert_not_called()
        self.assertEqual(json.loads(self.failures.read_text()), {"internal": 10000})
        self.assertEqual(json.loads(self.cache.read_text()), {})

        # VPN recovery does not bypass the cooldown, but expiry permits retry.
        probe, login, _ = self.run_main(now=10899)
        probe.assert_not_called()
        login.assert_not_called()
        probe, login, cleanup = self.run_main(now=10900)
        login.assert_called_once_with("internal")
        cleanup.assert_called_once_with()
        self.assertEqual(json.loads(self.failures.read_text()), {})

    def test_login_failure_is_also_cooled_down(self):
        _, login, cleanup = self.run_main(ok=False)
        login.assert_called_once_with("internal")
        cleanup.assert_not_called()
        probe, login, _ = self.run_main(now=10001)
        probe.assert_not_called()
        login.assert_not_called()

    def test_success_cache_keeps_original_format_and_two_hour_ttl(self):
        self.cache.write_text(json.dumps({"internal": 10000}))
        probe, login, _ = self.run_main(now=17199)
        probe.assert_not_called()
        login.assert_not_called()
        _, login, _ = self.run_main(now=17200)
        login.assert_called_once_with("internal")
        self.assertEqual(json.loads(self.cache.read_text()), {"internal": 17200})

    def test_cooldown_is_per_server(self):
        self.failures.write_text(json.dumps({"offline": 10000}))
        login = Mock(return_value=("online", True, ""))
        with (
            patch.dict(GLOBALS, {
                "http_mcp_servers": lambda: {
                    "offline": "https://offline.example/mcp",
                    "online": "https://online.example/mcp",
                },
                "server_reachable": lambda url: True,
                "login": login,
                "close_oauth_callback_tabs": lambda: None,
            }),
            patch("time.time", return_value=10001),
        ):
            self.assertEqual(HELPER["main"](), 0)
        login.assert_called_once_with("online")
        self.assertEqual(json.loads(self.failures.read_text()), {"offline": 10000})

    def test_caps_parallel_logins_without_skipping_extra_servers(self):
        servers = {f"server-{i}": "https://example.com/mcp" for i in range(11)}
        executor = Mock(wraps=GLOBALS["ThreadPoolExecutor"])
        with patch.dict(GLOBALS, {
            "http_mcp_servers": lambda: servers,
            "ThreadPoolExecutor": executor,
            "probe_and_login": lambda name, url: (name, True, ""),
            "close_oauth_callback_tabs": lambda: None,
        }):
            self.assertEqual(HELPER["main"](), 0)

        executor.assert_called_once_with(max_workers=10)
        self.assertEqual(set(json.loads(self.cache.read_text())), set(servers))

    def test_lock_skips_overlapping_hook_and_is_reusable_after_release(self):
        with self.lock.open("a") as lock:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
            probe, login, _ = self.run_main()
            probe.assert_not_called()
            login.assert_not_called()
        _, login, _ = self.run_main()
        login.assert_called_once_with("internal")

    def test_lock_error_skips_login(self):
        self.lock.mkdir()
        probe, login, _ = self.run_main()
        probe.assert_not_called()
        login.assert_not_called()

    def test_lock_is_released_after_exception(self):
        def fail():
            raise RuntimeError()

        with patch.dict(GLOBALS, {"run_logins": fail}):
            with self.assertRaises(RuntimeError):
                HELPER["main"]()
        _, login, _ = self.run_main()
        login.assert_called_once_with("internal")

    def test_invalid_cache_does_not_prevent_retry(self):
        for content in ("invalid", "[]", '{"internal": true}', '{"internal": NaN}'):
            with self.subTest(content=content):
                self.cache.write_text(content)
                self.failures.write_text(content)
                _, login, _ = self.run_main()
                login.assert_called_once_with("internal")

    def test_future_timestamps_do_not_suppress_login_indefinitely(self):
        self.cache.write_text('{"internal": 99999}')
        self.failures.write_text('{"internal": 99999}')
        _, login, _ = self.run_main()
        login.assert_called_once_with("internal")

    def test_cache_written_before_browser_cleanup(self):
        def cleanup():
            self.assertEqual(json.loads(self.cache.read_text()), {"internal": 10000})
            self.assertEqual(json.loads(self.failures.read_text()), {})

        with (
            patch.dict(GLOBALS, {
                "http_mcp_servers": lambda: {"internal": "https://example.com/mcp"},
                "probe_and_login": lambda name, url: (name, True, ""),
                "close_oauth_callback_tabs": cleanup,
            }),
            patch("time.time", return_value=10000),
        ):
            self.assertEqual(HELPER["main"](), 0)


class ProbeTest(unittest.TestCase):
    def test_probe_is_bounded_head_without_redirects_or_fail_on_http_error(self):
        with patch("subprocess.run", return_value=subprocess.CompletedProcess([], 0)) as run:
            self.assertTrue(HELPER["server_reachable"]("https://example.com/mcp"))
        command = run.call_args.args[0]
        self.assertEqual(command[:2], ["curl", "--disable"])
        self.assertIn("--head", command)
        self.assertNotIn("--fail", command)  # 401/403/405 remain reachable.
        self.assertNotIn("--location", command)
        self.assertEqual(command[command.index("--max-time") + 1], "3")
        self.assertEqual(run.call_args.kwargs["timeout"], 4)

    def test_transport_errors_skip_login(self):
        for error in (FileNotFoundError(), subprocess.TimeoutExpired("curl", 4)):
            with self.subTest(error=error), patch("subprocess.run", side_effect=error):
                self.assertFalse(HELPER["server_reachable"]("https://example.com/mcp"))
        for status in (5, 6, 7, 28, 60):  # proxy/DNS/connect/timeout/TLS failure
            with self.subTest(status=status), patch(
                "subprocess.run", return_value=subprocess.CompletedProcess([], status),
            ):
                self.assertFalse(HELPER["server_reachable"]("https://example.com/mcp"))

    def test_login_timeout_and_nonzero_exit_are_failures(self):
        with patch("subprocess.run", side_effect=subprocess.TimeoutExpired("codex", 30)):
            name, ok, message = HELPER["login"]("internal")
        self.assertEqual(name, "internal")
        self.assertFalse(ok)
        self.assertIn("timed out", message)
        with patch("subprocess.run", return_value=subprocess.CompletedProcess(
            [], 1, stdout="", stderr="failed",
        )):
            self.assertEqual(HELPER["login"]("internal"), ("internal", False, "failed"))


if __name__ == "__main__":
    unittest.main()
