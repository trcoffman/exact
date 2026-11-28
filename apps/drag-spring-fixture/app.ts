// The fixture asks for nothing: the view alone shows the case.
import type { Answer, Sources } from './app.contract.d.ts';

export const appId = 'com.exact.drag-spring-fixture';
export const grants = '';

const sources: Sources = {};
export const answer: Answer = (source, args, store, storage, native) =>
  sources[source](args, store, storage, native);
