import wasm from "../target/edge.wasm";
import { createWorker } from "../vendor/blood-web/js/blood-worker.js";

export default createWorker(wasm);
