import { NextResponse } from 'next/server'
import { getAuthenticatedUser, isSameOrigin } from '@/lib/api-helpers'
import { db } from '@/lib/db'
import { libraryBooks } from '@/lib/db/schema'

export async function POST(request: Request) {
  if (!isSameOrigin(request)) {
    return NextResponse.json({ error: 'Origem da solicitação inválida.' }, { status: 403 })
  }

  const user = await getAuthenticatedUser(request.headers)
  if (!user) return NextResponse.json({ error: 'É necessário entrar na conta.' }, { status: 401 })

  const body: unknown = await request.json().catch(() => null)
  if (!body || typeof body !== 'object' || !('title' in body) || typeof body.title !== 'string') {
    return NextResponse.json({ error: 'Informe um título válido.' }, { status: 400 })
  }

  const title = body.title.trim()
  if (!title || title.length > 180) {
    return NextResponse.json({ error: 'O título deve ter entre 1 e 180 caracteres.' }, { status: 400 })
  }

  try {
    const [book] = await db.insert(libraryBooks).values({ title }).returning({
      id: libraryBooks.id,
      title: libraryBooks.title,
      available: libraryBooks.available,
    })
    return NextResponse.json({ book }, { status: 201 })
  } catch (error) {
    if (typeof error === 'object' && error !== null && 'code' in error && error.code === '23505') {
      return NextResponse.json({ error: 'Esse título já está no catálogo.' }, { status: 409 })
    }
    return NextResponse.json({ error: 'Não foi possível cadastrar o livro.' }, { status: 500 })
  }
}
