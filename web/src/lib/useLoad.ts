import { useCallback, useEffect, useRef, useState } from 'react'
import { errorMessage } from './errors'

/** Loads data, and loads it again when the user comes back to the tab. */
export function useLoad<T>(loader: () => Promise<T>) {
  const [data, setData] = useState<T>()
  const [error, setError] = useState<string | null>(null)
  const latest = useRef(0)

  const load = useCallback(async () => {
    const run = ++latest.current
    try {
      const next = await loader()
      if (run !== latest.current) return // a newer request is already on its way
      setData(next)
      setError(null)
    } catch (e) {
      if (run === latest.current) setError(errorMessage(e))
    }
  }, [loader])

  useEffect(() => {
    const counter = latest
    const refresh = () => void load()
    refresh()
    window.addEventListener('focus', refresh)
    return () => {
      counter.current++ // ignore answers that arrive after leaving
      window.removeEventListener('focus', refresh)
    }
  }, [load])

  return { data, error, load }
}
