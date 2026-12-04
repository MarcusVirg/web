CREATE TABLE comments (
	id INTEGER PRIMARY KEY AUTOINCREMENT,
	blog_id TEXT NOT NULL CHECK (length(blog_id) BETWEEN 1 AND 256),
	author TEXT NOT NULL CHECK (length(author) BETWEEN 1 AND 128),
	comment TEXT NOT NULL CHECK (length(comment) BETWEEN 1 AND 10000),
	created_at TEXT NOT NULL,
	deleted_at TEXT
);

CREATE INDEX comments_by_blog_and_date
	ON comments (blog_id, created_at DESC, id DESC)
	WHERE deleted_at IS NULL;
