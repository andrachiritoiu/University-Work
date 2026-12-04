"use strict";

/** @type {import('sequelize-cli').Migration} */
module.exports = {
  async up(queryInterface, Sequelize) {
    const bookTags = [
      { BookId: 1, TagId: 1 }, // The Pragmatic Programmer - classic
      { BookId: 1, TagId: 4 }, // The Pragmatic Programmer - must-read
      { BookId: 2, TagId: 2 }, // Clean Code - bestseller
      { BookId: 2, TagId: 4 }, // Clean Code - must-read
      { BookId: 3, TagId: 3 }, // You Don't Know JS - beginner-friendly
      { BookId: 4, TagId: 1 }, // Dune - classic
      { BookId: 4, TagId: 2 }, // Dune - bestseller
      { BookId: 5, TagId: 1 }, // The Hobbit - classic
      { BookId: 5, TagId: 3 }, // The Hobbit - beginner-friendly
    ];
    const now = new Date();

    await queryInterface.bulkInsert(
      "BookTags",
      bookTags.map((bookTag) => ({
        ...bookTag,
        createdAt: now,
        updatedAt: now,
      })),
    );
  },

  async down(queryInterface, Sequelize) {
    /**
     * Add commands to revert seed here.
     *
     * Example:
     * await queryInterface.bulkDelete('People', null, {});
     */
    await queryInterface.bulkDelete("BookTags", null, {});
  },
};
