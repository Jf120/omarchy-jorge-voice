.pragma library

function nextMode(current) {
  if (current === "omarchy") return "nb-dark"
  if (current === "nb-dark") return "nb-light"
  return "omarchy"
}

function modeLabel(mode) {
  if (mode === "nb-dark") return "NB Dark"
  if (mode === "nb-light") return "NB Light"
  return "Omarchy"
}

function isNeoBrutalist(mode) {
  return mode === "nb-dark" || mode === "nb-light"
}

function palette(mode, omarchyColor) {
  if (mode === "nb-dark") {
    return {
      isNb: true,
      bgCanvas: "#111c26",
      bgSurface: "#182635",
      bgMuted: "#1f3144",
      bgHover: "#22364b",
      amberTint: "#2b2a1e",
      inkPrimary: "#f1ece1",
      inkSecondary: "#b7cad8",
      inkMuted: "#849bb0",
      accentPrimary: "#ffb703",
      accentHover: "#fb8500",
      accentSky: "#8ecae6",
      accentGreen: "#2a9d8f",
      accentRed: "#e63946",
      inkOnAccent: "#111315",
      borderStrong: "#cfd8e3",
      divider: "#2b3f54",
      shadowColor: "#060b10",
      radiusCard: 6,
      radiusControl: 4,
      shadowOffset: 2
    }
  }
  if (mode === "nb-light") {
    return {
      isNb: true,
      bgCanvas: "#f8f5ee",
      bgSurface: "#ffffff",
      bgMuted: "#efeae0",
      bgHover: "#f3efe6",
      amberTint: "#fff6db",
      inkPrimary: "#14171a",
      inkSecondary: "#4a535c",
      inkMuted: "#6c7680",
      accentPrimary: "#ffb703",
      accentHover: "#fb8500",
      accentSky: "#8ecae6",
      accentGreen: "#2a9d8f",
      accentRed: "#e63946",
      inkOnAccent: "#111315",
      borderStrong: "#1e2328",
      divider: "#dcd5c7",
      shadowColor: "#1e2328",
      radiusCard: 6,
      radiusControl: 4,
      shadowOffset: 2
    }
  }
  var fg = omarchyColor ? omarchyColor.popups.text : "#cacccc"
  var bg = omarchyColor ? omarchyColor.popups.background : "#101315"
  var acc = omarchyColor ? omarchyColor.accent : "#cacccc"
  var mut = omarchyColor ? omarchyColor.muted : "#707880"
  var urg = omarchyColor ? omarchyColor.urgent : "#a55555"
  var warn = omarchyColor ? omarchyColor.warning : "#c4a35a"
  return {
    isNb: false,
    bgCanvas: bg,
    bgSurface: Qt.lighter(bg, 1.18),
    bgMuted: Qt.lighter(bg, 1.28),
    bgHover: Qt.lighter(bg, 1.38),
    amberTint: Qt.lighter(bg, 1.32),
    inkPrimary: fg,
    inkSecondary: Qt.darker(fg, 1.18),
    inkMuted: mut,
    accentPrimary: acc,
    accentHover: Qt.lighter(acc, 1.12),
    accentSky: acc,
    accentGreen: acc,
    accentRed: urg,
    inkOnAccent: bg,
    borderStrong: omarchyColor ? omarchyColor.popups.border : acc,
    divider: mut,
    shadowColor: "transparent",
    radiusCard: 4,
    radiusControl: 3,
    shadowOffset: 0,
    warning: warn
  }
}
