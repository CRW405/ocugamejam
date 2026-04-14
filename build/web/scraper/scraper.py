import json
import random
import sys
import time
from urllib.parse import urljoin, urlparse

import requests
from bs4 import BeautifulSoup

SCRAPE_TIMEOUT_SECONDS = 20
RESOURCE_HEAD_TIMEOUT_SECONDS = 2
RESOURCE_METADATA_BUDGET_SECONDS = 6.0
MAX_RESOURCE_ENTRIES_PER_TYPE = 18
MAX_HTML_LINKS = 160
FALLBACK_URLS = [
    "https://example.com",
    "https://godotengine.org",
    "https://github.com",
    "https://wikipedia.org",
]


def get_file_info(base_url, resource_url, session):
    """Get filename and resource size via HTTP HEAD request."""
    full_url = urljoin(base_url, resource_url or "")
    filename = urlparse(full_url).path.split("/")[-1] or "index.html"
    try:
        response = session.head(full_url, timeout=RESOURCE_HEAD_TIMEOUT_SECONDS, allow_redirects=True)
        response.raise_for_status()
        size = int(response.headers.get("Content-Length", 0))
        return {"name": filename, "size": size, "url": full_url}
    except (requests.RequestException, ValueError):
        return {"name": filename, "size": 0, "url": full_url}


def _build_payload(scraped_url, response, session):
    soup = BeautifulSoup(response.text, "html.parser")
    title = soup.title.get_text(strip=True) if soup.title else "No Title"
    scrape_started = time.monotonic()
    css_resources = []
    js_resources = []
    image_resources = []
    _collect_resources(
        soup=soup,
        base_url=scraped_url,
        session=session,
        started_at=scrape_started,
        css_out=css_resources,
        js_out=js_resources,
        image_out=image_resources,
    )
    payload = {
        "url": scraped_url,
        "html": {
            "file_size": len(response.content),
            "title": title,
            "links": [urljoin(scraped_url, anchor["href"]) for anchor in soup.find_all("a", href=True)[:MAX_HTML_LINKS]],
        },
        "css": css_resources,
        "js": js_resources,
        "images": image_resources,
        "fragments": {
            "divs": [str(tag) for tag in soup.find_all("div")[:10]],
            "ps": [str(tag) for tag in soup.find_all("p")[:10]],
            "lists": [str(tag) for tag in soup.find_all(["ul", "ol"])[:5]],
        },
    }
    return payload


def _collect_resources(soup, base_url, session, started_at, css_out, js_out, image_out):
    seen_css = set()
    seen_js = set()
    seen_images = set()

    for link in soup.find_all("link", rel="stylesheet"):
        if not _within_resource_budget(started_at) or len(css_out) >= MAX_RESOURCE_ENTRIES_PER_TYPE:
            break
        resource_url = link.get("href")
        info = _resource_info_if_eligible(base_url, resource_url, seen_css, session)
        if info is not None:
            css_out.append(info)

    for script in soup.find_all("script", src=True):
        if not _within_resource_budget(started_at) or len(js_out) >= MAX_RESOURCE_ENTRIES_PER_TYPE:
            break
        resource_url = script.get("src")
        info = _resource_info_if_eligible(base_url, resource_url, seen_js, session)
        if info is not None:
            js_out.append(info)

    for image in soup.find_all("img", src=True):
        if not _within_resource_budget(started_at) or len(image_out) >= MAX_RESOURCE_ENTRIES_PER_TYPE:
            break
        resource_url = image.get("src")
        info = _resource_info_if_eligible(base_url, resource_url, seen_images, session)
        if info is not None:
            image_out.append(info)


def _within_resource_budget(started_at):
    return (time.monotonic() - started_at) < RESOURCE_METADATA_BUDGET_SECONDS


def _resource_info_if_eligible(base_url, resource_url, seen_urls, session):
    full_url = urljoin(base_url, resource_url or "").strip()
    if not (full_url.startswith("http://") or full_url.startswith("https://")):
        return None
    if full_url in seen_urls:
        return None
    seen_urls.add(full_url)
    return get_file_info(base_url, full_url, session)


def _pick_fallback_url(failed_url):
    eligible_urls = [url for url in FALLBACK_URLS if url != failed_url]
    if not eligible_urls:
        eligible_urls = FALLBACK_URLS
    return random.choice(eligible_urls)


def _fetch_with_timeout(session, target_url):
    response = session.get(target_url, timeout=SCRAPE_TIMEOUT_SECONDS)
    response.raise_for_status()
    return response


def scrape_detailed(url):
    target_url = (url or "").strip()
    if not target_url:
        print(json.dumps({"error": "No URL provided."}))
        return

    headers = {"User-Agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64) Chrome/119.0.0.0"}
    session = requests.Session()
    session.headers.update(headers)

    scraped_url = target_url
    fallback_used = False

    try:
        response = _fetch_with_timeout(session, target_url)
    except (requests.Timeout, requests.RequestException):
        scraped_url = _pick_fallback_url(target_url)
        fallback_used = True
        try:
            response = _fetch_with_timeout(session, scraped_url)
        except requests.RequestException as error:
            print(json.dumps({"error": f"Failed to scrape target and fallback URL: {error}"}))
            return

    payload = _build_payload(scraped_url, response, session)
    if fallback_used:
        payload["requested_url"] = target_url
        payload["fallback_used"] = True
    print(json.dumps(payload))


if __name__ == "__main__":
    if len(sys.argv) > 1:
        scrape_detailed(sys.argv[1])
