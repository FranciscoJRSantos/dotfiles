# Notes from the infrastructure review

## Decisions

- The speech gateway will be a single local process that owns the contract for
  both read-aloud and dictation. It delegates text-to-speech to the resident
  Piper server and dictation to the existing daemon; it contains no engine
  logic of its own.
- Summaries are cached by content hash, so asking for a shorter version of the
  same selection is instant and never calls the model twice.
- Selections shorter than about eight hundred characters are read verbatim.
  Summarizing a short paragraph costs more than it saves.
- read-aloud is English only. Dictation keeps explicit English and Portuguese
  key bindings because the recorder supports both languages.
- The service stays in the dotfiles repository as one stow package. Extracting
  it into its own project later is a directory move, not a rewrite.

## Open risks

- The model server can be killed by the out-of-memory killer when a browser is
  also open, so the unit must restart automatically.
- Summaries can hallucinate. The verbatim path stays one key away, and prompts
  are kept at low temperature without any conversational framing.
- The daemon that owns the microphone is maintained by one person; the gateway
  seam keeps its replacement to a single file.

## Next steps

1. Measure prompt and generation speed on the integrated GPU before writing
   production code.
2. Decide the text-to-speech backend from the same measurement.
3. Only then add the tiers and the cleanup hook.
