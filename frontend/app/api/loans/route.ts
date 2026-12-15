import { and, eq } from 'drizzle-orm'
import { NextResponse } from 'next/server'
import { getAuthenticatedUser, isSameOrigin } from '@/lib/api-helpers'
import { db } from '@/lib/db'
import { libraryBooks, libraryLoans } from '@/lib/db/schema'

export async function POST(request: Request) {
  if (!isSameOrigin(request)) {
    return NextResponse.json({ error: 'Origem da solicitação inválida.' }, { status: 403 })
  }

  const user = await getAuthenticatedUser(request.headers)
  if (!user) return NextResponse.json({ error: 'É necessário entrar na conta.' }, { status: 401 })

  const body: unknown = await request.json().catch(() => null)
  if (!body || typeof body !== 'object' || !('bookId' in body) || !Number.isSafeInteger(body.bookId) || (body.bookId as number) < 1) {
    return NextResponse.json({ error: 'Informe um livro válido.' }, { status: 400 })
  }

  const bookId = body.bookId as number
  const result = await db.transaction(async (tx) => {
    const [book] = await tx.select().from(libraryBooks).where(eq(libraryBooks.id, bookId)).for('update')
    if (!book) return { error: 'Livro não encontrado.', status: 404 as const }
    if (!book.available) return { error: 'Este livro já está emprestado.', status: 409 as const }

    await tx.update(libraryBooks)
      .set({ available: false })
      .where(and(eq(libraryBooks.id, bookId), eq(libraryBooks.available, true)))

    const [loan] = await tx.insert(libraryLoans).values({
      userId: user.id,
      bookId,
      active: true,
    }).returning({
      id: libraryLoans.id,
      bookId: libraryLoans.bookId,
      borrowedAt: libraryLoans.borrowedAt,
      active: libraryLoans.active,
    })

    return { loan, title: book.title }
  })

  if ('error' in result) {
    return NextResponse.json({ error: result.error }, { status: result.status })
  }

  return NextResponse.json(result, { status: 201 })
}
