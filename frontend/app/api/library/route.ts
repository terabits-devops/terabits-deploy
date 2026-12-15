import { desc, eq } from 'drizzle-orm'
import { NextResponse } from 'next/server'
import { getAuthenticatedUser } from '@/lib/api-helpers'
import { db } from '@/lib/db'
import { libraryBooks, libraryLoans } from '@/lib/db/schema'

export async function GET(request: Request) {
  const user = await getAuthenticatedUser(request.headers)
  if (!user) return NextResponse.json({ error: 'É necessário entrar na conta.' }, { status: 401 })

  const [books, loans] = await Promise.all([
    db.select({
      id: libraryBooks.id,
      title: libraryBooks.title,
      available: libraryBooks.available,
    }).from(libraryBooks).orderBy(libraryBooks.title),
    db.select({
      id: libraryLoans.id,
      bookId: libraryLoans.bookId,
      title: libraryBooks.title,
      borrowedAt: libraryLoans.borrowedAt,
      returnedAt: libraryLoans.returnedAt,
      active: libraryLoans.active,
    })
      .from(libraryLoans)
      .innerJoin(libraryBooks, eq(libraryLoans.bookId, libraryBooks.id))
      .where(eq(libraryLoans.userId, user.id))
      .orderBy(desc(libraryLoans.borrowedAt)),
  ])

  return NextResponse.json({ books, loans })
}
