const { sequelize, User, Post } = require('./models');
const {
  findFirstUser,
  findUserById,
  findUsersByIds,
  createUser,
  updateUser,
  findUserWithPosts,
  searchPosts,
} = require('./app');

// Setup: Sync database and seed data before all tests
beforeAll(async () => {
  await sequelize.sync({ force: true });
});

// Cleanup: Close database connection after all tests
afterAll(async () => {
  await sequelize.close();
});

// Reset database before each test
beforeEach(async () => {
  await User.destroy({ where: {}, truncate: true, cascade: true });
  await Post.destroy({ where: {}, truncate: true, cascade: true });
});

describe('E1 - User Model Definition', () => {
  it('should have User model defined', () => {
    expect(User).toBeDefined();
    expect(User.name).toBe('User');
  });

  it('should have correct User model attributes', () => {
    const attributes = User.getAttributes();

    expect(attributes.id).toBeDefined();
    expect(attributes.id.primaryKey).toBe(true);
    expect(attributes.id.autoIncrement).toBe(true);

    expect(attributes.name).toBeDefined();
    expect(attributes.name.allowNull).toBe(false);

    expect(attributes.email).toBeDefined();
    expect(attributes.email.allowNull).toBe(false);
    expect(attributes.email.unique).toBe(true);

    expect(attributes.age).toBeDefined();
    expect(attributes.age.allowNull).toBe(true);

    expect(attributes.createdAt).toBeDefined();
    expect(attributes.updatedAt).toBeDefined();
  });

  it('should use correct table name', () => {
    expect(User.tableName).toBe('users');
  });
});

describe('E2 - Post Model Definition', () => {
  it('should have Post model defined', () => {
    expect(Post).toBeDefined();
    expect(Post.name).toBe('Post');
  });

  it('should have correct Post model attributes', () => {
    const attributes = Post.getAttributes();

    expect(attributes.id).toBeDefined();
    expect(attributes.id.primaryKey).toBe(true);
    expect(attributes.id.autoIncrement).toBe(true);

    expect(attributes.title).toBeDefined();
    expect(attributes.title.allowNull).toBe(false);

    expect(attributes.content).toBeDefined();
    expect(attributes.content.allowNull).toBe(false);

    expect(attributes.published).toBeDefined();
    expect(attributes.published.defaultValue).toBe(false);

    expect(attributes.userId).toBeDefined();
    expect(attributes.userId.allowNull).toBe(false);

    expect(attributes.createdAt).toBeDefined();
    expect(attributes.updatedAt).toBeDefined();
  });

  it('should use correct table name', () => {
    expect(Post.tableName).toBe('posts');
  });
});

describe('E3 - Model Associations', () => {
  it('should have User hasMany Posts association', () => {
    const associations = User.associations;
    expect(associations.posts).toBeDefined();
    expect(associations.posts.associationType).toBe('HasMany');
  });

  it('should have Post belongsTo User association', () => {
    const associations = Post.associations;
    expect(associations.author).toBeDefined();
    expect(associations.author.associationType).toBe('BelongsTo');
  });

  it('should be able to create related records', async () => {
    const user = await User.create({ name: 'Test', email: 'test@example.com', age: 25 });
    const post = await Post.create({
      userId: user.id,
      title: 'Test Post',
      content: 'Content',
      published: true
    });

    expect(post.userId).toBe(user.id);
  });
});

describe('E4 - Find First User', () => {
  it('should return the first user when users exist', async () => {
    await User.create({ name: 'Alice', email: 'alice@example.com', age: 25 });
    await User.create({ name: 'Bob', email: 'bob@example.com', age: 30 });

    const user = await findFirstUser();

    expect(user).not.toBeNull();
    expect(user.name).toBe('Alice');
  });

  it('should return null when no users exist', async () => {
    const user = await findFirstUser();
    expect(user).toBeNull();
  });
});

describe('E5 - Find User by Primary Key', () => {
  it('should find a user by their ID', async () => {
    const created = await User.create({ name: 'Charlie', email: 'charlie@example.com', age: 28 });

    const user = await findUserById(created.id);

    expect(user).not.toBeNull();
    expect(user.id).toBe(created.id);
    expect(user.name).toBe('Charlie');
    expect(user.email).toBe('charlie@example.com');
  });

  it('should return null for non-existent ID', async () => {
    const user = await findUserById(999);
    expect(user).toBeNull();
  });
});

describe('E6 - Find Users by Multiple IDs', () => {
  it('should find all users with matching IDs', async () => {
    const user1 = await User.create({ name: 'User1', email: 'user1@example.com', age: 20 });
    const user2 = await User.create({ name: 'User2', email: 'user2@example.com', age: 21 });
    const user3 = await User.create({ name: 'User3', email: 'user3@example.com', age: 22 });

    const users = await findUsersByIds([user1.id, user3.id]);

    expect(users).toHaveLength(2);
    expect(users.map(u => u.id)).toContain(user1.id);
    expect(users.map(u => u.id)).toContain(user3.id);
    expect(users.map(u => u.id)).not.toContain(user2.id);
  });

  it('should return empty array when no IDs match', async () => {
    await User.create({ name: 'User1', email: 'user1@example.com', age: 20 });

    const users = await findUsersByIds([999, 1000]);

    expect(users).toHaveLength(0);
  });

  it('should return empty array for empty ID list', async () => {
    await User.create({ name: 'User1', email: 'user1@example.com', age: 20 });

    const users = await findUsersByIds([]);

    expect(users).toHaveLength(0);
  });
});

describe('E7 - Create a New User', () => {
  it('should create a user with all fields', async () => {
    const user = await createUser('Diana', 'diana@example.com', 35);

    expect(user).not.toBeNull();
    expect(user.id).toBeDefined();
    expect(user.name).toBe('Diana');
    expect(user.email).toBe('diana@example.com');
    expect(user.age).toBe(35);
    expect(user.createdAt).toBeDefined();
    expect(user.updatedAt).toBeDefined();
  });

  it('should create a user without age', async () => {
    const user = await createUser('Eve', 'eve@example.com');

    expect(user).not.toBeNull();
    expect(user.name).toBe('Eve');
    expect(user.email).toBe('eve@example.com');
    expect(user.age).toBeNull();
  });

  it('should persist the user to the database', async () => {
    const created = await createUser('Frank', 'frank@example.com', 40);

    const found = await User.findByPk(created.id);

    expect(found).not.toBeNull();
    expect(found.name).toBe('Frank');
  });
});

describe('E8 - Update User by ID', () => {
  it('should update user fields', async () => {
    const user = await User.create({ name: 'Grace', email: 'grace@example.com', age: 27 });

    const rowsUpdated = await updateUser(user.id, { name: 'Grace Updated', age: 28 });

    expect(rowsUpdated).toBe(1);

    const updated = await User.findByPk(user.id);
    expect(updated.name).toBe('Grace Updated');
    expect(updated.age).toBe(28);
    expect(updated.email).toBe('grace@example.com'); // unchanged
  });

  it('should return 0 when user does not exist', async () => {
    const rowsUpdated = await updateUser(999, { name: 'Nobody' });

    expect(rowsUpdated).toBe(0);
  });

  it('should update only specified fields', async () => {
    const user = await User.create({ name: 'Henry', email: 'henry@example.com', age: 33 });

    await updateUser(user.id, { age: 34 });

    const updated = await User.findByPk(user.id);
    expect(updated.name).toBe('Henry');
    expect(updated.age).toBe(34);
  });
});

describe('E9 - Find User with Their Posts', () => {
  it('should find user with all their posts', async () => {
    const user = await User.create({ name: 'Ivy', email: 'ivy@example.com', age: 29 });
    await Post.create({ userId: user.id, title: 'First Post', content: 'Hello World', published: true });
    await Post.create({ userId: user.id, title: 'Second Post', content: 'Goodbye World', published: false });

    const result = await findUserWithPosts(user.id);

    expect(result).not.toBeNull();
    expect(result.name).toBe('Ivy');
    expect(result.posts).toBeDefined();
    expect(result.posts).toHaveLength(2);
    expect(result.posts[0].title).toBe('First Post');
    expect(result.posts[1].title).toBe('Second Post');
  });

  it('should return user with empty posts array if no posts exist', async () => {
    const user = await User.create({ name: 'Jack', email: 'jack@example.com', age: 31 });

    const result = await findUserWithPosts(user.id);

    expect(result).not.toBeNull();
    expect(result.posts).toBeDefined();
    expect(result.posts).toHaveLength(0);
  });

  it('should return null for non-existent user', async () => {
    const result = await findUserWithPosts(999);

    expect(result).toBeNull();
  });
});

describe('E10 - Search Posts by Keyword', () => {
  beforeEach(async () => {
    const user = await User.create({ name: 'Karen', email: 'karen@example.com', age: 26 });
    await Post.create({ userId: user.id, title: 'JavaScript Basics', content: 'Learn the fundamentals', published: true });
    await Post.create({ userId: user.id, title: 'Advanced Python', content: 'Deep dive into Python', published: true });
    await Post.create({ userId: user.id, title: 'Web Development', content: 'JavaScript and CSS tips', published: false });
  });

  it('should find posts with keyword in title', async () => {
    const posts = await searchPosts('JavaScript');

    expect(posts).toHaveLength(2);
    expect(posts.some(p => p.title === 'JavaScript Basics')).toBe(true);
    expect(posts.some(p => p.title === 'Web Development')).toBe(true);
  });

  it('should find posts with keyword in content', async () => {
    const posts = await searchPosts('Python');

    expect(posts).toHaveLength(1);
    expect(posts[0].title).toBe('Advanced Python');
  });

  it('should handle case-insensitive search', async () => {
    const posts = await searchPosts('javascript');

    expect(posts).toHaveLength(2);
    expect(posts.some(p => p.title === 'JavaScript Basics')).toBe(true);
  });

  it('should return empty array when no matches found', async () => {
    const posts = await searchPosts('Ruby');

    expect(posts).toHaveLength(0);
  });

  it('should handle partial matches', async () => {
    const posts = await searchPosts('Java');

    expect(posts).toHaveLength(2);
  });
});
