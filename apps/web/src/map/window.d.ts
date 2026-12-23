import type { Stage } from "@road-to-sixty/map/stage";

declare global {
  interface Window {
    mapStage?: Stage;           // the page's map, while developing: for pictures of a chosen spot
  }
}
