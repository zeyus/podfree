import pytest

from podfree_ml import rss

FEED = b"""<?xml version="1.0"?>
<rss xmlns:itunes="http://www.itunes.com/dtds/podcast-1.0.dtd"><channel>
<item><title>Winter Gardens and Blackbirds</title><guid>g1</guid>
  <pubDate>Mon, 05 Jun 2023 07:00:00 GMT</pubDate><itunes:duration>01:02:03</itunes:duration>
  <enclosure url="https://cdn.example/1.mp3" type="audio/mpeg"/></item>
<item><title>No enclosure</title></item>
<item><title>Robin Placeholder</title><guid>g2</guid><itunes:duration>3600</itunes:duration>
  <enclosure url="https://cdn.example/2.mp3"/></item>
</channel></rss>"""


def test_parse_feed_and_durations():
    items = rss.parse_feed(FEED)
    assert [i.title for i in items] == ["Winter Gardens and Blackbirds", "Robin Placeholder"]
    assert items[0].duration == 3723 and items[1].duration == 3600
    assert items[0].published is not None and items[1].published is None
    assert rss.parse_duration("12:34") == 754 and rss.parse_duration("abc") is None


@pytest.mark.parametrize(
    ("yt", "feed", "match"),
    [
        (
            "68. Winter Gardens and Blackbirds | The Morning Porch Podcast",
            "Winter Gardens and Blackbirds",
            True,
        ),
        (
            "Dr. Anna Example: The Neuroscience of Speech | Example Lab Podcast #213",
            "Dr. Anna Example: The Neuroscience of Speech, Language & Music",
            True,
        ),
        (
            "LATE SHOW #572 - JOHN EXAMPLE + JANE SAMPLE",
            "LS #572 - JOHN EXAMPLE + JANE SAMPLE",
            True,
        ),
        ("Sam on the Debate Around City Parks", "A Boxer's Comeback", False),
    ],
)
def test_title_matching(yt, feed, match):
    assert (rss.title_score(yt, feed) >= 0.8) is match


def test_match_items_duration_window_and_uniqueness():
    items = rss.parse_feed(FEED)
    videos = [
        ("v1", "68. Winter Gardens and Blackbirds | The Morning Porch Podcast", 3723.4, None),
        ("v2", "Winter Gardens and Blackbirds (reupload)", 3723.4, None),  # item already used
        ("v3", "Orchard Podcast #223 | Robin Placeholder", 3700.0, None),  # feed 100 s SHORTER: no
    ]
    out = rss.match_items(videos, items)
    assert [m["videoID"] for m in out] == ["v1"]
    assert out[0]["dur_match"] is True


def test_download_selection_filters_language_and_caps_episodes_per_show():
    import polars as pl

    from podfree_ml.download import DownloadConfig, select_todo

    # interleaved like rss-match writes it: each show's 1st episode, then 2nd, ...
    rows = [(f"{ch}{k}", ch) for k in range(4) for ch in ("A", "B", "C")]
    manifest = pl.DataFrame(rows, schema=["videoID", "channelID"], orient="row")
    langs = {v: {"A": "es", "B": "en", "C": "pt"}[ch] for v, ch in rows}

    def pick(done=(), have=(), **kw):
        cfg = DownloadConfig(**kw)
        return select_todo(manifest, set(done), set(have), cfg, langs)["videoID"].to_list()

    assert pick(exclude_langs=("en",)) == ["A0", "C0", "A1", "C1", "A2", "C2", "A3", "C3"]
    assert pick(langs=("pt",)) == ["C0", "C1", "C2", "C3"]
    # the cap counts episodes already downloaded (A0, A1) and keeps manifest order
    assert pick(done={"A0", "A1"}, have={"A0", "A1"}, per_show=2, exclude_langs=("en",)) == [
        "C0",
        "C1",
    ]
    assert pick(done={"A0"}, have={"A0"}, per_show=2) == ["B0", "C0", "A1", "B1", "C1"]
    # a permanent failure (handled, not downloaded) doesn't use up the show's share
    assert pick(done={"A0"}, per_show=1, langs=("es",)) == ["A1"]
    # only shows whose channel hashes to the given splits (val/test stay as audited);
    # ch0, ch3, ch7 hash to train, val, test
    m2 = pl.DataFrame({"videoID": ["t", "v", "x"], "channelID": ["ch0", "ch3", "ch7"]})

    def pick2(**kw):
        return select_todo(m2, set(), set(), DownloadConfig(**kw))["videoID"].to_list()

    assert pick2(splits=("train",)) == ["t"]
    assert pick2(splits=("val", "test")) == ["v", "x"]
    assert pick2() == ["t", "v", "x"]


class _Trickle:
    """A response that returns ``rate`` bytes per (fake) second."""

    def __init__(self, clock: list[float], rate: int, total: int):
        self.clock, self.rate, self.left = clock, rate, total

    def __enter__(self):
        return self

    def __exit__(self, *a):
        return False

    def read(self, n: int) -> bytes:
        k = min(n, self.rate, self.left)
        self.left -= k
        self.clock[0] += 1.0
        return b"x" * k


@pytest.mark.parametrize(("rate", "ok"), [(64_000, True), (2_000, False)])
def test_download_enclosure_aborts_a_trickling_connection(tmp_path, monkeypatch, rate, ok):
    clock = [0.0]
    monkeypatch.setattr(rss.time, "monotonic", lambda: clock[0])
    monkeypatch.setattr(
        rss.urllib.request, "urlopen", lambda *a, **k: _Trickle(clock, rate, 300 * rate)
    )
    dest = tmp_path / "f"
    if ok:
        rss.download_enclosure("https://cdn.example/1.mp3", dest)
        assert dest.stat().st_size == 300 * rate
    else:
        with pytest.raises(TimeoutError):
            rss.download_enclosure("https://cdn.example/1.mp3", dest)
        assert clock[0] <= 61  # gave up after one window, not after 300 s
