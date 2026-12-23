import type { FormEvent, ReactNode, RefObject } from "react";

import BottomSheet from "@/components/ui/BottomSheet";

/**
 * Something opened over a page (CLAUDE.md, Design language): a glass sheet
 * from the bottom (BottomSheet). It has the title on the left, one text action on the
 * right (`closeLabel`: Annuller, Færdig), and the main button (`footer`) at
 * the bottom. With `onSubmit` it is a form, so Enter sends it.
 */
export default function Sheet({
  open,
  onClose,
  title,
  hideTitle,
  closeLabel,
  footer,
  onSubmit,
  busy = false,
  origin,
  edge,
  children,
}: {
  open: boolean;
  onClose: () => void;
  title: string;
  /** Only for screen readers: the sheet shows it itself. */
  hideTitle?: boolean;
  closeLabel: string;
  footer?: ReactNode;
  onSubmit?: (e: FormEvent<HTMLFormElement>) => void;
  /** A request is running: neither a tap outside nor Esc closes it. */
  busy?: boolean;
  /** The button the sheet grows out of, and the edge it stands on (BottomSheet, #169). */
  origin?: RefObject<HTMLElement | null>;
  edge?: "bottom" | "top";
  children: ReactNode;
}) {
  return (
    <BottomSheet
      open={open}
      onClose={onClose}
      title={title}
      hideTitle={hideTitle}
      doneLabel={closeLabel}
      footer={footer}
      onSubmit={onSubmit}
      busy={busy}
      origin={origin}
      edge={edge}
    >
      {children}
    </BottomSheet>
  );
}
