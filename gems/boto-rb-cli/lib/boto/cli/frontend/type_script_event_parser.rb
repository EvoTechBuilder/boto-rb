# frozen_string_literal: true

module Boto
  module CLI
    module Frontend
      # The SSE parser of src/api/boto/events.ts, written after the HTML spec: it takes text in pieces of any size
      # and dispatches events only on a blank line. It needs no fetch, so it is kept apart and tested alone.
      class TypeScriptEventParser
        SOURCE = <<~'TS'
          const BOM = "\uFEFF";
          const LINE_END = /\r\n|\r|\n/;

          // Feeds on text in pieces of any size; a CR at the end of a piece may be the start of a CRLF.
          export function createEventParser(
            onEvent: (type: string, data: string, id: string | undefined) => void,
            onRetry: (ms: number) => void,
          ): { push(chunk: string): void } {
            let partial = "";
            let started = false;
            let skipLineFeed = false;
            let lastId: string | undefined;
            let eventType = "";
            let dataLines: string[] = [];

            function setField(name: string, value: string): void {
              switch (name) {
                case "event":
                  eventType = value;
                  break;
                case "data":
                  dataLines.push(value);
                  break;
                case "id":
                  if (!value.includes("\0")) lastId = value;
                  break;
                case "retry":
                  if (/^[0-9]+$/.test(value)) onRetry(Number(value));
                  break;
              }
            }

            function handleLine(line: string): void {
              if (line === "") {
                dispatch();
              } else if (!line.startsWith(":")) {
                const colon = line.indexOf(":");
                const name = colon === -1 ? line : line.slice(0, colon);
                setField(name, colon === -1 ? "" : line.slice(colon + 1).replace(/^ /, ""));
              }
            }

            function dispatch(): void {
              if (dataLines.length === 0) {
                eventType = "";
                return;
              }
              const type = eventType || "message";
              const data = dataLines.join("\n");
              eventType = "";
              dataLines = [];
              onEvent(type, data, lastId);
            }

            return {
              push(chunk: string): void {
                if (chunk.length === 0) return;
                let text = chunk;
                if (!started) {
                  started = true;
                  if (text.startsWith(BOM)) text = text.slice(1);
                }
                if (skipLineFeed && text.startsWith("\n")) text = text.slice(1);
                skipLineFeed = text.endsWith("\r");
                const lines = (partial + text).split(LINE_END);
                partial = lines.pop() ?? "";
                lines.forEach((line) => handleLine(line));
              },
            };
          }

        TS
      end
    end
  end
end
