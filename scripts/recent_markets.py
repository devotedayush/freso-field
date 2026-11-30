"""Read recent central Uttar Pradesh mandi reports with a shared in-process cache."""

import json
import subprocess
import threading
import time
from copy import deepcopy
from datetime import date, datetime, timedelta, timezone

if __package__:
    from . import refresh_markets as source
else:
    import refresh_markets as source


class MarketRefreshError(RuntimeError):
    """A safe-to-display explanation for an unavailable refresh."""


_INDIA = timezone(timedelta(hours=5, minutes=30))
_LOCK = threading.Lock()
_cache_key = None
_expires = 0.0
_report = None
_error = None


def _india_day(now):
    if now is None:
        return datetime.now(_INDIA).date()
    if isinstance(now, datetime):
        return (now.astimezone(_INDIA) if now.tzinfo else now).date()
    if isinstance(now, date):
        return now
    raise TypeError("now must be a date or datetime")


def _lookup(today, baseline):
    deadline = time.monotonic() + 14

    def fetch(url):
        remaining = deadline - time.monotonic()
        if remaining <= 0:
            raise MarketRefreshError("The official market source took too long to respond.")
        timeout = min(5, remaining)
        response = subprocess.run(
            ["curl", "--fail", "--silent", "--location", "--retry", "1",
             "--retry-max-time", "5", "--proto", "=https",
             "--proto-redir", "=https", "--max-redirs", "3", "--max-filesize", "2097152",
             "--max-time", f"{timeout:.3f}", url],
            capture_output=True, timeout=remaining + 0.1,
        )
        if response.returncode:
            raise MarketRefreshError("The official market source could not be reached. Try again later.")
        return response.stdout

    download = source.download_parameters(fetch)
    for offset in range(3):
        day = today - timedelta(days=offset)
        if day < baseline:
            break
        try:
            report = source.snapshot(day, download=download, fetch=fetch)
        except source.InsufficientObservations:
            continue
        if len(json.dumps(report, ensure_ascii=False).encode("utf-8")) > 512 * 1024:
            raise MarketRefreshError("The published market report is too large to verify.")
        return report
    raise MarketRefreshError("No recent reporting day has comparable prices for all three crops.")


def recent_snapshot(now=None):
    """Return a verified report from today or the two prior Indian calendar days.

    A report older than the bundled snapshot is never returned. Errors preserve
    the caller's existing data. Successful lookups are cached for 15 minutes.
    """
    global _cache_key, _expires, _error, _report
    today = _india_day(now)
    try:
        baseline = date.fromisoformat(json.loads(source.DESTINATION.read_bytes())["asOf"])
    except (OSError, ValueError, TypeError, KeyError):
        raise MarketRefreshError("The date of the bundled market report could not be verified.") from None

    if not _LOCK.acquire(timeout=15):
        raise MarketRefreshError("A market refresh is still running. Try again shortly.")
    try:
        key = (today, baseline)
        if key != _cache_key or time.monotonic() >= _expires:
            try:
                result = _lookup(today, baseline)
                _report, _error = result, None
            except MarketRefreshError as exc:
                _report, _error = None, str(exc)
            except (OSError, subprocess.TimeoutExpired):
                _report, _error = None, "The official market source could not be reached. Try again later."
            except (ValueError, KeyError, TypeError, IndexError, OverflowError):
                _report, _error = None, "The official market report could not be verified."
            _cache_key = key
            _expires = time.monotonic() + (60 if _error else 900)
        if _error:
            raise MarketRefreshError(_error)
        return deepcopy(_report)
    finally:
        _LOCK.release()
