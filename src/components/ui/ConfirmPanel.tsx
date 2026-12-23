import { useState, type ReactNode } from "react";

import BottomSheet from "@/components/ui/BottomSheet";
import FlowButton from "@/components/ui/FlowButton";
import Notice from "@/components/ui/Notice";
import { useT } from "@/i18n/lang";

/**
 * The second step before anything that needs a "yes": what will happen, then
 * the button that does it beside a way back. Red (`danger`) when something
 * is lost for good, neutral when nothing is (choosing another primary
 * calendar). `children` sits between the message and the buttons, for a
 * word to type before a deletion; `confirmDisabled` holds the button until
 * it is typed. It is a small sheet of its own (#227), wherever it is put.
 */
export default function ConfirmPanel({
  tone = "danger",
  title,
  message,
  confirmLabel,
  cancelLabel,
  busy,
  error,
  confirmDisabled = false,
  onConfirm,
  onCancel,
  children,
}: {
  tone?: "danger" | "neutral";
  /** Defaults to "Are you sure?". */
  title?: string;
  message: ReactNode;
  confirmLabel: ReactNode;
  /** Defaults to "Cancel". */
  cancelLabel?: string;
  busy: boolean;
  error?: string | null;
  confirmDisabled?: boolean;
  onConfirm: () => void;
  onCancel: () => void;
  children?: ReactNode;
}) {
  return (
    <ConfirmSheet
      danger={tone === "danger"}
      title={title}
      message={message}
      confirmLabel={confirmLabel}
      cancelLabel={cancelLabel}
      busy={busy}
      error={error}
      confirmDisabled={confirmDisabled}
      onConfirm={onConfirm}
      onCancel={onCancel}
    >
      {children}
    </ConfirmSheet>
  );
}

function ConfirmSheet({
  danger,
  title,
  message,
  confirmLabel,
  cancelLabel,
  busy,
  error,
  confirmDisabled,
  onConfirm,
  onCancel,
  children,
}: {
  danger: boolean;
  title?: string;
  message: ReactNode;
  confirmLabel: ReactNode;
  cancelLabel?: string;
  busy: boolean;
  error?: string | null;
  confirmDisabled: boolean;
  onConfirm: () => void;
  onCancel: () => void;
  children?: ReactNode;
}) {
  const t = useT();
  // Annuller slides it away first; the page then forgets it.
  const [open, setOpen] = useState(true);
  return (
    <BottomSheet
      open={open}
      onClose={() => setOpen(false)}
      onClosed={onCancel}
      title={title ?? t.common.areYouSure}
      doneLabel={cancelLabel ?? t.common.cancel}
      busy={busy}
      footer={
        <FlowButton danger={danger} onClick={onConfirm} disabled={confirmDisabled} busy={busy}>
          {confirmLabel}
        </FlowButton>
      }
    >
      <div className="text-[0.9375rem] text-foreground">{message}</div>
      {children}
      {error && (
        <Notice tone="error" bare className="mt-3">
          {error}
        </Notice>
      )}
    </BottomSheet>
  );
}
