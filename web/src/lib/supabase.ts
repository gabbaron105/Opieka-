import { createClient } from '@supabase/supabase-js'

const url = import.meta.env.VITE_SUPABASE_URL
const key = import.meta.env.VITE_SUPABASE_PUBLISHABLE_KEY
if (!url || !key) throw new Error('Missing Supabase settings: copy .env.example to .env.local')

export const supabase = createClient(url, key)
export const googleEnabled = import.meta.env.VITE_GOOGLE_ENABLED === 'true'
