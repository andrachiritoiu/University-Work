// Run with: node playground.js
const { Author, Book, sequelize } = require("./models");

async function main() {
  // Methods added by Author.hasMany(Book) and Book.belongsTo(Author)
  const authorMethods = Object.keys(Author.prototype);
  console.log(authorMethods.filter((key) => key.includes("Book")));
  const bookMethods = Object.keys(Book.prototype);
  console.log(bookMethods.filter((key) => key.includes("Author")));

  // Lazy loading: one extra query every time we ask for related data
  const author = await Author.findByPk(2);
  const books = await author.getBooks();
  const titles = books.map((book) => book.title);
  console.log(author.name, "wrote", titles);
  console.log("Number of books:", await author.countBooks());

  const book = await Book.findByPk(4);
  const bookAuthor = await book.getAuthor();
  console.log(book.title, "was written by", bookAuthor.name);

  // Eager loading: authors together with their books, in one query (JOIN)
  const authors = await Author.findAll({ include: Book });
  for (const a of authors) {
    console.log(a.name, "->", a.Books.length, "book(s)");
  }
}

main().finally(() => sequelize.close());
