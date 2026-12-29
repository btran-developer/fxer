// Which parts of the `fxer` command an agent ran, in order, for the checks of all scenarios.
const { readFileSync } = require("node:fs")

/** `F=/…/fxer; "$F" review` as `/…/fxer review`. */
const spelledOut = (command) => {
  for (const [whole, name, , path] of [...command.matchAll(/\b(\w+)=(['"]?)([^\s;'"]*\/Resources\/fxer)\2(?=[\s;&]|$)/g)]) {
    command = command.replace(whole, "").replace(new RegExp(`(['"]?)\\$(?:${name}\\b|\\{${name}\\})\\1`, "g"), () => path)
  }
  return command
}

/** `["manual", "review"]`, from the transcript of a run. */
exports.askedOf = (transcript) => {
  const commands = readFileSync(transcript, "utf8").split("\n").flatMap((line) => {
    let event
    try { event = JSON.parse(line) } catch { return [] }
    const uses = event.type === "assistant" ? event.message?.content ?? [] : []
    return uses.filter((use) => use.type === "tool_use" && use.name === "Bash").map((use) => String(use.input?.command))
  })
  return commands.map(spelledOut).flatMap((command) => [...command.matchAll(/(?:\/Resources\/|^\s*|[;&|(\n]\s*)fxer['"]?(?=\s|$)[ \t]*([\w-]*)/g)].map((match) => match[1] || "nothing"))
}
