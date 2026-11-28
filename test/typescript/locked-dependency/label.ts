import colors from "picocolors";

export function label(value: number): string {
  return colors.createColors(false).green(String(value));
}
