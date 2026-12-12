import type { ButtonHTMLAttributes } from "react";

type Size = "large" | "default" | "small";

// Each size sets its height, padding and text itself: a caller's own classes
// for these would lose to Button's, as nothing merges them (#61).
const sizes: Record<Size, string> = {
  large: "h-10 rounded-[10px] px-3.5 text-sm",
  default: "h-9 rounded-[9px] px-3.5 text-[13px]",
  small: "h-[30px] rounded-lg px-3 text-xs",
};

// cream: the one main action on a screen. outline: everything else.
export function Button({
  look = "outline",
  size = "default",
  className = "",
  ...rest
}: ButtonHTMLAttributes<HTMLButtonElement> & { look?: "cream" | "outline"; size?: Size }) {
  const looks = {
    cream: "bg-cream text-ink",
    outline: "border border-outline bg-panel text-text",
  };
  return <button type="button" className={`font-medium disabled:opacity-50 ${sizes[size]} ${looks[look]} ${className}`} {...rest} />;
}
