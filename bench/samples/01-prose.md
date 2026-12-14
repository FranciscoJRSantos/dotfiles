The single most important property of a local speech stack is that it never
makes you wait without telling you why. When the key is pressed, the first
chunk of audio should begin within about a second, because everything after
that is just backlog. That one second is the entire budget: it covers reading
the selected text from the Wayland primary selection, stripping markdown and
terminal escapes, splitting the result into sentence-sized chunks, synthesizing
the first sentence, and handing the PCM stream to the audio server.

Everything downstream of that first chunk is invisible to the user as long as
the queue stays ahead of playback. A resident voice model is what makes this
possible; loading the model on every invocation costs roughly three seconds on
this machine, which is more than the whole budget. Keeping the model warm in a
background process trades a small amount of memory for the difference between
an instant response and a broken-feeling tool.

The same reasoning applies to dictation. Transcription latency is dominated by
model loading and by language auto-detection, not by the audio itself. Pinning
the language with an explicit key binding removes two to three seconds from
short utterances, which is the difference between dictating a sentence and
waiting for one. When an automatic path is slow, the fix is usually to stop
guessing rather than to optimize the guess.
