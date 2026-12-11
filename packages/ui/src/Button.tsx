import type { ButtonHTMLAttributes } from "react";

type Size = "default" | "small";

const sizes: Record<Size, string> = {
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
