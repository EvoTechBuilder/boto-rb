// Helpers shared by the e2e specs: the requests the page sends to the boto endpoints, and the
// states an element goes through (classes, data-leaving, inline transform) while the DOM changes.

// Opens a page with live components and waits for its stream: the server subscribes before it answers, so a publish
// after this reaches the page (one sent while the stream connects would be lost).
export async function gotoLive(page, path) {
  const stream = page.waitForResponse((response) => response.url().includes("/_boto/web/events"));
  await page.goto(path);
  await stream;
}

export function botoRequests(page) {
  const requests = [];
  page.on("request", (request) => {
    if (!request.url().includes("/_boto/web")) return;
    let kind = null;
    try {
      kind = request.postDataJSON()?.kind ?? null;
    } catch {
      kind = null;
    }
    requests.push({ method: request.method(), url: request.url(), kind });
  });
  return requests;
}

// Starts recording, in the page, every state of the elements matching selector (the closest one to each mutation).
export async function recordMutations(page, selector) {
  await page.evaluate((selector) => {
    const seen = (window.__seen = []);
    const note = (node) => {
      const base = node?.nodeType === 1 ? node : node?.parentElement;
      const el = base?.closest(selector);
      if (el) seen.push({ classes: el.getAttribute("class") ?? "", leaving: el.hasAttribute("data-leaving"), transform: el.style.transform });
    };
    new MutationObserver((records) => {
      for (const record of records) {
        note(record.target);
        record.addedNodes.forEach(note);
      }
    }).observe(document.body, { subtree: true, childList: true, attributes: true });
  }, selector);
}

export function recorded(page) {
  return page.evaluate(() => window.__seen);
}
