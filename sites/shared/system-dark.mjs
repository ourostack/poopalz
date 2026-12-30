/**
 * Ouro HX's tokens go dark under a `.dark` class. These sites follow the phone's own setting without a script, so each
 * `.dark` block is written again for a dark phone, as Ouro's plain stylesheets do. `.light` on <html> keeps a page light.
 */
export const systemDark = () => ({
  postcssPlugin: "system-dark",
  OnceExit(root, { AtRule }) {
    root.walkRules((rule) => {
      if (rule.selector !== ".dark") return;
      const media = new AtRule({ name: "media", params: "(prefers-color-scheme: dark)" });
      media.append(rule.clone({ selector: ":root:where(:not(.light, .dark))" }));
      rule.after(media);
    });
  },
});
