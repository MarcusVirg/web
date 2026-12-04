import { z } from 'zod'

export const AddComment = z.object({
	blogId: z.string().trim().min(1).max(256),
	author: z.string().trim().min(1).max(128),
	comment: z.string().trim().min(1).max(10000)
})

export const GetComments = z.object({
	blogId: z.string().trim().min(1).max(256)
})

export const DeleteComment = z.object({
	blogId: z.string().trim().min(1).max(256),
	commentId: z.coerce.number().int().positive()
})
