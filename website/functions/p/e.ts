import { collect, type Env } from '../../../scripts/analytics/collect.ts'

export const onRequest: PagesFunction<Env> = collect
