import { and, eq } from 'drizzle-orm'
import { NextResponse } from 'next/server'
import { getAuthenticatedUser, isSameOrigin } from '@/lib/api-helpers'
import { db } from '@/lib/db'
import { libraryBooks, libraryLoans } from '@/lib/db/schema'

export async function POST(request: Request, context: { params: Promise<{ loanId: string }> }) {
  if (!isSameOrigin(request)) {
    return NextResponse.json({ error: 'Origem da solicitação inválida.' }, { status: 403 })
  }

  const user = await getAuthenticatedUser(request.headers)
  if (!user) return NextResponse.json({ error: 'É necessário entrar na conta.' }, { status: 401 })

  const { loanId: rawLoanId } = await context.params
  const loanId = Number(rawLoanId)
  if (!Number.isSafeInteger(loanId) || loanId < 1) {
    return NextResponse.json({ error: 'Empréstimo não encontrado.' }, { status: 404 })
  }

  const result = await db.transaction(async (tx) => {
    const [loan] = await tx.select().from(libraryLoans)
      .where(and(eq(libraryLoans.id, loanId), eq(libraryLoans.userId, user.id)))
      .for('update')

    if (!loan) return { error: 'Empréstimo não encontrado.', status: 404 as const }
    if (!loan.active) return { error: 'Este empréstimo já foi devolvido.', status: 409 as const }

    const returnedAt = new Date()
    await tx.update(libraryLoans)
      .set({ active: false, returnedAt })
      .where(and(eq(libraryLoans.id, loanId), eq(libraryLoans.userId, user.id), eq(libraryLoans.active, true)))
    await tx.update(libraryBooks)
      .set({ available: true })
      .where(eq(libraryBooks.id, loan.bookId))

    return { ok: true, returnedAt }
  })

  if ('error' in result) {
    return NextResponse.json({ error: result.error }, { status: result.status })
  }

  return NextResponse.json(result)
}
