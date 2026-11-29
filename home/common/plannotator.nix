# Plannotator's Claude Code skills (/plannotator-review, -annotate, -last,
# -inbox, and the plannotator CLI guide). Pinned to the same release as the
# binary in pkgs/plannotator.nix. These are the five skills upstream's install.sh
# copies to ~/.claude/skills for Claude Code.
{ pkgs, ... }:
let
  skills = "${pkgs.plannotator.skills}/apps/skills";
in
{
  home.file = {
    ".claude/skills/plannotator-review".source = "${skills}/claude/plannotator-review";
    ".claude/skills/plannotator-annotate".source = "${skills}/claude/plannotator-annotate";
    ".claude/skills/plannotator-last".source = "${skills}/claude/plannotator-last";
    ".claude/skills/plannotator-inbox".source = "${skills}/claude/plannotator-inbox";
    ".claude/skills/plannotator".source = "${skills}/core/plannotator";
  };
}
