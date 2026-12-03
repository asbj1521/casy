import { useState, type ReactNode } from "react";
import { Sparkles } from "lucide-react";

import { useSpeechInput } from "@/hooks/useSpeechInput";
import SoundWave from "@/components/ui/SoundWave";
import { useLang, useT } from "@/i18n/lang";
import { cn } from "@/lib/utils";

/**
 * The box to write (or say) a description or more details in. Also Tell
 * Casy's (#116): the same box, with its own words passed in.
 */
export function Composer({
  initial,
  big,
  compact,
  label,
  note,
  placeholder,
  sendLabel,
  onSend,
  onCancel,
  glassSend = false,
}: {
  /** What the box starts with: the text whose answer failed, or nothing. */
  initial: string;
  /** The first description: the screen's main thing, so a big box. */
  big: boolean;
  /** Sized for a computer's box rather than a phone's screen. */
  compact: boolean;
  /** What the box is, for screen readers (the placeholder may say more). */
  label: string;
  /** Small print beside the buttons (a computer's box, which has no room under it). */
  note?: ReactNode;
  placeholder: string;
  sendLabel: string;
  onSend: (text: string) => void;
  onCancel?: () => void;
  /**
   * The send button as a glass capsule with orange text (the design
   * language, #193), not solid orange: that is kept for Planlæg med AI.
   */
  glassSend?: boolean;
}) {
  const t = useT();
  const words = t.aiPlan;
  const { lang } = useLang();
  const [draft, setDraft] = useState(initial);
  // What was typed before the microphone went on; speech is added after it.
  const [before, setBefore] = useState("");
  const speech = useSpeechInput(lang, (heard) => setDraft(before ? `${before} ${heard}` : heard));

  function send() {
    speech.stop();
    if (draft.trim()) onSend(draft);
  }

  return (
    <div className="flex flex-col gap-2">
      <div
        className={cn(
          "rounded-2xl border bg-card transition focus-within:border-primary focus-within:ring-2 focus-within:ring-primary/20",
          big && "border-orange-200 shadow-sm",
          speech.listening && "border-primary ring-2 ring-primary/20",
        )}
      >
        <textarea
          value={draft}
          onChange={(e) => setDraft(e.target.value)}
          onKeyDown={(e) => {
            // Enter sends on a computer; Shift+Enter is a new line.
            if (e.key === "Enter" && !e.shiftKey && !e.nativeEvent.isComposing) {
              e.preventDefault();
              send();
            }
          }}
          rows={big ? 6 : compact ? 2 : 3}
          maxLength={500}
          placeholder={speech.listening ? words.listening : placeholder}
          aria-label={label}
          className={cn(
            "block w-full resize-none rounded-2xl bg-transparent px-3.5 pt-3 text-foreground outline-none placeholder:text-muted-foreground",
            big && !compact ? "text-[1.0625rem] leading-relaxed" : "text-[1rem] leading-6",
          )}
        />
        {/* Wraps where the box is narrow (beside the summary), the buttons
            moving to a line of their own rather than out of the box. */}
        <div className="flex flex-wrap items-center justify-between gap-2 px-2 pb-2">
          {speech.supported ? (
            // The waveform people know from voice assistants (#106): it says
            // "talk to me" at a glance, and moves faster while listening.
            <button
              type="button"
              onClick={() => {
                if (speech.listening) speech.stop();
                else {
                  setBefore(draft.trim());
                  speech.start();
                }
              }}
              aria-pressed={speech.listening}
              aria-label={speech.listening ? words.stopSpeaking : words.speak}
              title={speech.listening ? words.stopSpeaking : words.speak}
              className={cn(
                "relative inline-flex h-11 w-11 shrink-0 items-center justify-center rounded-full transition active:scale-95",
                speech.listening
                  ? "bg-red-600 text-white hover:bg-red-700"
                  : "bg-orange-50 text-primary hover:bg-orange-100",
              )}
            >
              <span
                aria-hidden
                className={cn(
                  "animate-sound-ring pointer-events-none absolute inset-0 rounded-full",
                  speech.listening ? "bg-red-600/40" : "bg-primary/30",
                )}
              />
              <SoundWave listening={speech.listening} className="relative" />
            </button>
          ) : (
            <span />
          )}
          {note && (
            <p className="min-w-0 flex-1 text-[11px] leading-tight text-muted-foreground">{note}</p>
          )}
          <div className="ml-auto flex shrink-0 items-center gap-1">
            {onCancel && (
              <button
                type="button"
                onClick={() => {
                  speech.stop();
                  onCancel();
                }}
                className="h-10 rounded-full px-3 text-[0.9375rem] font-medium text-muted-foreground transition hover:bg-secondary hover:text-foreground"
              >
                {words.cancel}
              </button>
            )}
            <button
              type="button"
              onClick={send}
              disabled={!draft.trim()}
              className={cn(
                "inline-flex h-10 items-center gap-1.5 rounded-full px-3.5 text-[0.9375rem] font-bold transition disabled:opacity-50",
                glassSend
                  ? "glass-pill text-primary active:scale-[0.98]"
                  : "bg-cta text-white hover:bg-cta-hover",
              )}
            >
              <Sparkles className="h-4 w-4" />
              {sendLabel}
            </button>
          </div>
        </div>
      </div>
      {speech.error && (
        <p className="text-sm text-red-700">
          {speech.error === "denied" ? words.micDenied : words.micFailed}
          {speech.errorDetail && (
            <span className="mt-0.5 block text-xs opacity-80">({speech.errorDetail})</span>
          )}
        </p>
      )}
    </div>
  );
}
