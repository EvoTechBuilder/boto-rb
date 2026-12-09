// What the browser tells the server (browser.location, .language, .time_zone) and the commands an action's answer runs.

export function browserInfo(env = globalThis) {
  return {
    location: env.location.pathname + env.location.search,
    language: env.navigator.language,
    time_zone: Intl.DateTimeFormat().resolvedOptions().timeZone,
  };
}

// navigate(path, history) is the navigation's (see navigation.js). A command the server does not know is ignored.
export function createCommands({ navigate, env = globalThis }) {
  const commands = {
    navigate: (path) => navigate(path, "push"),
    replace: (path) => navigate(path, "replace"),
    back: () => env.history.back(),
    copy: (text) => env.navigator.clipboard.writeText(text),
    focus: (selector) => env.document.querySelector(selector)?.focus(),
    scroll_to: (selector) => env.document.querySelector(selector)?.scrollIntoView(),
  };
  return (list) => {
    for (const [name, ...args] of list) commands[name]?.(...args);
  };
}
