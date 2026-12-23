// Where the map's files are: its art, and the world timeline's, which the
// server makes each night. The engine (packages/map) is told, as it knows
// no site's settings.
export const ART: string = import.meta.env.PUBLIC_MAP_ART || "/map";
export const NIGHTS: string = import.meta.env.PUBLIC_TIMELINE || "/map/timeline";
