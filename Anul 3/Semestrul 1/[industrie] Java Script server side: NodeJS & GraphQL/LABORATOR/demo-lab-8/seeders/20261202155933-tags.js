"use strict";

/** @type {import('sequelize-cli').Migration} */
module.exports = {
  async up(queryInterface, Sequelize) {
    const tags = [
      { id: 1, name: "classic" },
      { id: 2, name: "bestseller" },
      { id: 3, name: "beginner-friendly" },
      { id: 4, name: "must-read" },
    ];
    const now = new Date();

    await queryInterface.bulkInsert(
      "Tags",
      tags.map((tag) => ({ ...tag, createdAt: now, updatedAt: now })),
    );
  },

  async down(queryInterface, Sequelize) {
    await queryInterface.bulkDelete("Tags", null, {});
  },
};
